import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/di/providers.dart';
import '../../../core/utils/formatters.dart';
import '../domain/reader_entities.dart';

String colorToHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color hexToColor(String hex) {
  final String h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFFFE066);
}

/// Diálogo para crear/editar una nota contextual.
Future<String?> showNoteEditor(BuildContext context, {String initial = '', String quoted = ''}) {
  final TextEditingController ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(initial.isEmpty ? 'Nueva nota' : 'Editar nota'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (quoted.isNotEmpty) ...<Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AetherColors.carbonRaised,
                  borderRadius: BorderRadius.circular(10),
                  border: const Border(left: BorderSide(color: AetherColors.cyan, width: 3)),
                ),
                child: Text('“$quoted”', maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(fontStyle: FontStyle.italic)),
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: ctrl,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(hintText: 'Escribe tu nota…'),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, ctrl.text.trim()), child: const Text('Guardar')),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

/// Lista de subrayados, notas y marcadores del libro.
class AnnotationsSheet extends ConsumerWidget {
  const AnnotationsSheet({required this.bookId, required this.onJump, super.key});

  final String bookId;
  final ValueChanged<int> onJump;

  static Future<void> show(BuildContext context, {required String bookId, required ValueChanged<int> onJump}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (BuildContext context) => FractionallySizedBox(
          heightFactor: 0.75,
          child: AnnotationsSheet(bookId: bookId, onJump: onJump),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<AnnotationEntity> items = ref.watch(annotationsForBookProvider(bookId)).value ?? const <AnnotationEntity>[];
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 12, 8),
          child: Row(
            children: <Widget>[
              Text('Notas y subrayados', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 8),
              Text('${items.length}', style: const TextStyle(color: AetherColors.cyan, fontWeight: FontWeight.w800)),
              const Spacer(),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Selecciona texto y pulsa “Subrayar” o Ctrl+M.\nUsa Ctrl+B para marcar la página.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AetherColors.textSecondary, height: 1.5),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int index) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int i) {
                    final AnnotationEntity a = items[i];
                    final Color c = a.kind == AnnotationKind.bookmark ? AetherColors.amber : hexToColor(a.colorHex);
                    return Material(
                      color: AetherColors.carbonRaised,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.pop(context);
                          onJump(a.pageNumber);
                        },
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border(left: BorderSide(color: c, width: 4)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '${switch (a.kind) {
                                        AnnotationKind.bookmark => 'Marcador',
                                        AnnotationKind.note => 'Nota',
                                        AnnotationKind.highlight => 'Subrayado',
                                      }} · Pág. ${a.pageNumber + 1} · ${Formatters.relative(a.createdAt)}',
                                      style: const TextStyle(fontSize: 11, color: AetherColors.textMuted),
                                    ),
                                    if (a.selectedText.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 4),
                                      Text('“${a.selectedText}”',
                                          maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontStyle: FontStyle.italic)),
                                    ],
                                    if (a.noteContent.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 4),
                                      Text(a.noteContent, style: const TextStyle(color: AetherColors.textSecondary)),
                                    ],
                                  ],
                                ),
                              ),
                              if (a.kind != AnnotationKind.bookmark)
                                IconButton(
                                  tooltip: 'Editar nota',
                                  icon: const Icon(Icons.edit_note_rounded, size: 20),
                                  onPressed: () async {
                                    final String? text =
                                        await showNoteEditor(context, initial: a.noteContent, quoted: a.selectedText);
                                    if (text != null) {
                                      await ref.read(annotationRepositoryProvider).upsert(
                                            a.copyWith(
                                              noteContent: text,
                                              updatedAt: DateTime.now(),
                                            ),
                                          );
                                    }
                                  },
                                ),
                              IconButton(
                                tooltip: 'Eliminar',
                                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                                onPressed: () => ref.read(annotationRepositoryProvider).softDelete(a.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
