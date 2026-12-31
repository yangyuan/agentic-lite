import 'package:flutter/foundation.dart';

enum TransferPhase { transferring, verifying, saving }

/// A read-only view of an in-flight model installation, with cancellation.
abstract interface class ModelTransfer implements Listenable {
  TransferPhase get phase;
  double? get progress;
  void cancel();
}
