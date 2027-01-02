import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the other side of [nativeChannel] is written.
bool get onAPhone =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// What the app asks of the phone itself (see MainActivity.kt and, for the few
/// things an iPhone does, AppDelegate.swift).
const nativeChannel = MethodChannel('ec.mueveteuio.app/native');
