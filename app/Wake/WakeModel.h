// The "Hey Jarvis" listener's model, run on the ONNX Runtime that comes with
// sherpa-onnx, so the app carries one engine and not two.
// In C because the runtime's interface is C.

#ifndef WAKE_MODEL_H
#define WAKE_MODEL_H

#include <stdint.h>

/// Samples in one step: 80 ms at 16 kHz.
#define WAKE_STEP 1280

typedef struct WakeModel WakeModel;

/// Loads the model and lets it hear two seconds of silence. NULL when it cannot.
WakeModel *_Nullable wake_open(const char *_Nonnull path);

/// Hears WAKE_STEP samples, -1 to 1. How sure it is of the words, 0 to 1, or -1 on failure.
float wake_step(WakeModel *_Nonnull model, const float *_Nonnull samples);

/// Forgets everything heard so far.
void wake_reset(WakeModel *_Nonnull model);

void wake_close(WakeModel *_Nullable model);

#endif
