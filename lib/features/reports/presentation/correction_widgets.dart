import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../application/corrections.dart';

/// Asks whether the bus stops at [stop], where nobody has confirmed it. Once
/// answered it says what was said, and lets the rider change it.
class StopQuestion extends ConsumerStatefulWidget {
  const StopQuestion({
    super.key,
    required this.stop,
    this.line,
    this.mapped = false,
    this.onAnswer,
  });

  final Stop stop;

  /// The bus in question; null for any of them.
  final TransitLine? line;

  /// Somebody has: nothing is asked, but it can be denied.
  final bool mapped;

  final VoidCallback? onAnswer;

  @override
  ConsumerState<StopQuestion> createState() => _StopQuestionState();
}

class _StopQuestionState extends ConsumerState<StopQuestion> {
  bool _again = false;

  void _answer(bool stops) {
    setState(() => _again = false);
    ref.read(hapticsProvider).success();
    ref
        .read(correctionsProvider.notifier)
        .add(
          Correction.stop(
            widget.stop.id,
            stops: stops,
            lineId: widget.line?.id,
          ),
        );
    widget.onAnswer?.call();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(correctionsProvider);
    final said = ref
        .read(correctionsProvider.notifier)
        .stopsAt(widget.stop.id, widget.line?.id);
    final tt = Theme.of(context).textTheme;
    final bus = widget.line?.badgeLabel ?? 'el bus';
    if (said != null && !_again) {
      return Row(
        children: [
          Expanded(
            child: NumText(
              said
                  ? 'Dijiste que aquí sí para.'
                  : 'Dijiste que aquí no para. Ya no te enviaremos a esta '
                        'esquina${widget.line == null ? '' : ' por $bus'}.',
              style: tt.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _again = true),
            child: const Text('Cambiar'),
          ),
        ],
      );
    }
    if (widget.mapped && !_again) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => _answer(false),
          child: const Text('El bus no para aquí'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NumText('¿Aquí para $bus?', style: tt.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            OutlinedButton(
              onPressed: () => _answer(true),
              child: const Text('Sí para'),
            ),
            OutlinedButton(
              onPressed: () => _answer(false),
              child: const Text('No para'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks for the name of a route the app does not have; [name] is what they
/// were looking for.
Future<void> showMissingRouteSheet(BuildContext context, {String name = ''}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _MissingRoute(name),
    );

class _MissingRoute extends ConsumerStatefulWidget {
  const _MissingRoute(this.name);

  final String name;

  @override
  ConsumerState<_MissingRoute> createState() => _MissingRouteState();
}

class _MissingRouteState extends ConsumerState<_MissingRoute> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _send() {
    final sign = _name.text.trim();
    if (sign.length < 3) return;
    final messenger = ScaffoldMessenger.of(context);
    ref.read(correctionsProvider.notifier).add(Correction.missing(sign));
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ref.read(mueveteApiProvider) == null
                ? 'Anotada en tu teléfono. Todavía no podemos recibirla.'
                : '¡Gracias, pana! La buscaremos.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('¿Qué ruta falta?', style: tt.headlineSmall),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _send(),
            decoration: const InputDecoration(
              labelText: 'Lo que dice el letrero del bus',
              hintText: 'Solanda, La Y, Kennedy',
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ListenableBuilder(
            listenable: _name,
            builder: (context, _) => FilledButton(
              onPressed: _name.text.trim().length < 3 ? null : _send,
              child: const Text('Avisar'),
            ),
          ),
        ],
      ),
    );
  }
}
