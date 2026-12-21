// One streaming model: `chunk` and its memory go in, `score` and the new memory come
// out. Each part of the memory is an input X with an output X_out of the same shape.
// The steps are those of LiveKit WakeWord's own Swift client (Apache-2.0).

#include "WakeModel.h"

#include <onnxruntime/onnxruntime_c_api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MOST_PARTS 24
#define MOST_DIMS 8
#define WARM_STEPS 25

typedef struct {
  char *input;
  char *output;
  void *now;   // what the model remembers
  void *next;  // where the next memory is written
  void *warm;  // the memory after silence, for wake_reset
  size_t bytes;
  int64_t shape[MOST_DIMS];
  size_t dims;
  ONNXTensorElementDataType type;
} Part;

struct WakeModel {
  const OrtApi *api;
  OrtEnv *env;
  OrtSession *session;
  OrtMemoryInfo *memory;
  Part parts[MOST_PARTS];
  size_t count;
};

/// True when the call worked. An error is thrown away: the caller only needs to know.
static int ok(const OrtApi *api, OrtStatus *status) {
  if (!status) return 1;
  api->ReleaseStatus(status);
  return 0;
}

static char *joined(const char *a, const char *b) {
  size_t size = strlen(a) + strlen(b) + 1;
  char *text = malloc(size);
  if (text) snprintf(text, size, "%s%s", a, b);
  return text;
}

static void *contents(const char *path, size_t *size) {
  FILE *file = fopen(path, "rb");
  if (!file) return NULL;
  void *data = NULL;
  long length = 0;
  if (fseek(file, 0, SEEK_END) == 0 && (length = ftell(file)) > 0 && fseek(file, 0, SEEK_SET) == 0) {
    data = malloc((size_t)length);
    if (data && fread(data, 1, (size_t)length, file) != (size_t)length) {
      free(data);
      data = NULL;
    }
  }
  fclose(file);
  *size = (size_t)length;
  return data;
}

/// Reads one input's shape and makes room for it.
static int describe(WakeModel *m, size_t index, Part *part) {
  const OrtApi *api = m->api;
  OrtTypeInfo *info = NULL;
  const OrtTensorTypeAndShapeInfo *tensor = NULL;
  if (!ok(api, api->SessionGetInputTypeInfo(m->session, index, &info))) return 0;
  int good = ok(api, api->CastTypeInfoToTensorInfo(info, &tensor)) && tensor
    && ok(api, api->GetTensorElementType(tensor, &part->type))
    && ok(api, api->GetDimensionsCount(tensor, &part->dims)) && part->dims <= MOST_DIMS
    && ok(api, api->GetDimensions(tensor, part->shape, part->dims));
  api->ReleaseTypeInfo(info);
  if (!good) return 0;
  size_t values = 1;
  for (size_t i = 0; i < part->dims; i++) {
    if (part->shape[i] <= 0) return 0;
    values *= (size_t)part->shape[i];
  }
  if (part->type == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT) {
    part->bytes = values * sizeof(float);
  } else if (part->type == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64) {
    part->bytes = values * sizeof(int64_t);
  } else {
    return 0;
  }
  part->now = calloc(1, part->bytes);
  part->next = calloc(1, part->bytes);
  part->warm = calloc(1, part->bytes);
  return part->now && part->next && part->warm;
}

static int prepare(WakeModel *m, const char *path) {
  const OrtApi *api = m->api;
  OrtSessionOptions *options = NULL;
  OrtAllocator *allocator = NULL;
  size_t size = 0;
  size_t inputs = 0;
  if (!ok(api, api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "wake", &m->env))) return 0;
  if (!ok(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &m->memory))) return 0;
  if (!ok(api, api->GetAllocatorWithDefaultOptions(&allocator))) return 0;

  void *data = contents(path, &size);
  if (!data) return 0;
  // One thread: it runs all the time, so it must stay light.
  int good = ok(api, api->CreateSessionOptions(&options))
    && ok(api, api->SetIntraOpNumThreads(options, 1))
    && ok(api, api->SetInterOpNumThreads(options, 1))
    && ok(api, api->CreateSessionFromArray(m->env, data, size, options, &m->session));
  if (options) api->ReleaseSessionOptions(options);
  free(data);
  if (!good || !ok(api, api->SessionGetInputCount(m->session, &inputs))) return 0;

  int hasChunk = 0;
  for (size_t i = 0; i < inputs; i++) {
    char *name = NULL;
    if (!ok(api, api->SessionGetInputName(m->session, i, allocator, &name))) return 0;
    if (strcmp(name, "chunk") == 0) {
      hasChunk = 1;
      ok(api, api->AllocatorFree(allocator, name));
      continue;
    }
    if (m->count == MOST_PARTS) {
      ok(api, api->AllocatorFree(allocator, name));
      return 0;
    }
    Part *part = &m->parts[m->count++];
    part->input = joined(name, "");
    part->output = joined(name, "_out");
    ok(api, api->AllocatorFree(allocator, name));
    if (!part->input || !part->output || !describe(m, i, part)) return 0;
  }
  if (!hasChunk) return 0;

  float silence[WAKE_STEP] = {0};
  for (int i = 0; i < WARM_STEPS; i++) {
    if (wake_step(m, silence) < 0) return 0;
  }
  for (size_t i = 0; i < m->count; i++) memcpy(m->parts[i].warm, m->parts[i].now, m->parts[i].bytes);
  return 1;
}

WakeModel *wake_open(const char *path) {
  WakeModel *m = calloc(1, sizeof(WakeModel));
  if (!m) return NULL;
  m->api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
  if (m->api && prepare(m, path)) return m;
  wake_close(m);
  return NULL;
}

float wake_step(WakeModel *m, const float *samples) {
  const OrtApi *api = m->api;
  const char *names[MOST_PARTS + 1] = {"chunk"};
  const char *outNames[MOST_PARTS + 1] = {"score"};
  OrtValue *values[MOST_PARTS + 1] = {0};
  OrtValue *outputs[MOST_PARTS + 1] = {0};
  const int64_t chunkShape[2] = {1, WAKE_STEP};
  const int64_t scoreShape[1] = {1};
  float score = -1;

  int good = ok(api, api->CreateTensorWithDataAsOrtValue(
      m->memory, (void *)samples, WAKE_STEP * sizeof(float), chunkShape, 2,
      ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &values[0]))
    && ok(api, api->CreateTensorWithDataAsOrtValue(
      m->memory, &score, sizeof(float), scoreShape, 1, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &outputs[0]));
  for (size_t i = 0; good && i < m->count; i++) {
    Part *p = &m->parts[i];
    names[i + 1] = p->input;
    outNames[i + 1] = p->output;
    good = ok(api, api->CreateTensorWithDataAsOrtValue(
        m->memory, p->now, p->bytes, p->shape, p->dims, p->type, &values[i + 1]))
      && ok(api, api->CreateTensorWithDataAsOrtValue(
        m->memory, p->next, p->bytes, p->shape, p->dims, p->type, &outputs[i + 1]));
  }
  good = good && ok(api, api->Run(
      m->session, NULL, names, (const OrtValue *const *)values, m->count + 1, outNames, m->count + 1, outputs));
  for (size_t i = 0; i <= m->count; i++) {
    if (values[i]) api->ReleaseValue(values[i]);
    if (outputs[i]) api->ReleaseValue(outputs[i]);
  }
  if (!good) return -1;
  for (size_t i = 0; i < m->count; i++) {
    void *old = m->parts[i].now;
    m->parts[i].now = m->parts[i].next;
    m->parts[i].next = old;
  }
  return score;
}

void wake_reset(WakeModel *m) {
  for (size_t i = 0; i < m->count; i++) memcpy(m->parts[i].now, m->parts[i].warm, m->parts[i].bytes);
}

void wake_close(WakeModel *m) {
  if (!m) return;
  for (size_t i = 0; i < m->count; i++) {
    free(m->parts[i].input);
    free(m->parts[i].output);
    free(m->parts[i].now);
    free(m->parts[i].next);
    free(m->parts[i].warm);
  }
  if (m->session) m->api->ReleaseSession(m->session);
  if (m->memory) m->api->ReleaseMemoryInfo(m->memory);
  if (m->env) m->api->ReleaseEnv(m->env);
  free(m);
}
