import '../../../../domain/model_names.dart';
import '../../../../domain/models/chat_item.dart';

/// What the model picker says on Auto (decision 0017: the choice is never
/// hidden): its label, with what it chose for [route], the last answer that
/// says where it went; and its tooltip, with why. [name] gives a
/// connection's name from its id.
({String label, String tooltip}) autoRoute(TurnSummary? route, String? Function(String) name) {
  final id = route?.engineId;
  if (route == null || id == null) {
    return (label: 'Auto', tooltip: 'Auto: Helmy picks the connection and model for each message');
  }
  final connection = name(id) ?? id;
  final model = route.model == null ? null : modelLabel(route.model!);
  final why = route.why?.trim() ?? '';
  return (
    label: 'Auto · ${model ?? connection}',
    tooltip: [
      'Auto chose $connection${model == null ? '' : ' ($model)'} for the last answer'
          '${why.isEmpty ? '.' : ': $why.'}',
      'It picks again for each message.',
    ].join(' '),
  );
}
