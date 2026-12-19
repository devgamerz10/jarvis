// Compiled into both the app and the widget extension: the app sends it, the widget draws it.

import ActivityKit
import JarvisCore

struct JarvisActivity: ActivityAttributes {
  typealias ContentState = LiveState
}
