// Copied from sherpa_onnx 2.0.4 (https://github.com/k2-fsa/sherpa-onnx, flutter/sherpa_onnx/lib/src),
// Apache License 2.0 (LICENSE beside this file). Unchanged but for this note: Helmy loads the
// library itself, downloaded on first use, so the package's bundled libraries stay out of the app.
// ignore_for_file: type=lint
// Copyright (c)  2026  Xiaomi Corporation

/// Exported Vosk/Kaldi ONNX model directory, including graph and feature files.
/// In Flutter apps, copy the model directory from assets to the filesystem first.
class KaldiModelConfig {
  const KaldiModelConfig({this.modelDir = ''});

  factory KaldiModelConfig.fromJson(Map<String, dynamic> json) {
    return KaldiModelConfig(modelDir: json['modelDir'] as String? ?? '');
  }

  @override
  String toString() => 'KaldiModelConfig(modelDir: $modelDir)';

  Map<String, dynamic> toJson() => {'modelDir': modelDir};

  final String modelDir;
}
