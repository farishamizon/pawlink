import 'dart:async';
import 'dart:js_interop';

@JS('window.addEventListener')
external void _addListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeListener(JSString type, JSFunction listener);

Stream<bool> get publicPetNetworkChanges {
  late final StreamController<bool> controller;
  final offline = (() => controller.add(false)).toJS;
  final online = (() => controller.add(true)).toJS;
  controller = StreamController<bool>(
    sync: true,
    onListen: () {
      _addListener('offline'.toJS, offline);
      _addListener('online'.toJS, online);
    },
    onCancel: () {
      _removeListener('offline'.toJS, offline);
      _removeListener('online'.toJS, online);
    },
  );
  return controller.stream;
}
