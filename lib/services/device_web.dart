import 'dart:js_interop';

@JS('navigator.gpu')
external _Gpu? get _gpu;

extension type _Gpu(JSObject _) implements JSObject {
  external JSPromise<_Adapter?> requestAdapter();
}

extension type _Adapter(JSObject _) implements JSObject {
  external _Info? get info;
  external bool? get isFallbackAdapter;
}

extension type _Info(JSObject _) implements JSObject {
  external bool? get isFallbackAdapter;
}

/// Check before offering a multi-GB download. Driver and memory limits are
/// still checked by the runtime at engine initialization.
Future<bool> supportsInference() async {
  try {
    final adapter = await _gpu?.requestAdapter().toDart.timeout(
      const Duration(seconds: 8),
    );
    return adapter != null &&
        !(adapter.info?.isFallbackAdapter ??
            adapter.isFallbackAdapter ??
            false);
  } catch (_) {
    return false;
  }
}
