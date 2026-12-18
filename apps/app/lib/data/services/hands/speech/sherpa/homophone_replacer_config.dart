// Copied from sherpa_onnx 2.0.4 (https://github.com/k2-fsa/sherpa-onnx, flutter/sherpa_onnx/lib/src),
// Apache License 2.0 (LICENSE beside this file). Unchanged but for this note: Helmy loads the
// library itself, downloaded on first use, so the package's bundled libraries stay out of the app.
// ignore_for_file: type=lint
// Copyright (c)  2025  Xiaomi Corporation

/// Optional resources for homophone replacement during decoding.
///
/// Set [lexicon] and [ruleFsts] when using models or grammars that support
/// homophone-aware post-processing.
class HomophoneReplacerConfig {
  const HomophoneReplacerConfig({this.dictDir = '', this.lexicon = '', this.ruleFsts = ''});

  factory HomophoneReplacerConfig.fromJson(Map<String, dynamic> json) {
    return HomophoneReplacerConfig(
      lexicon: json['lexicon'] as String? ?? '',
      ruleFsts: json['ruleFsts'] as String? ?? '',
    );
  }

  @override
  String toString() {
    return 'HomophoneReplacerConfig(lexicon: $lexicon, ruleFsts: $ruleFsts)';
  }

  Map<String, dynamic> toJson() => {'lexicon': lexicon, 'ruleFsts': ruleFsts};

  final String dictDir; // unused
  final String lexicon;
  final String ruleFsts;
}
