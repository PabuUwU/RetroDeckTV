import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'catalog.dart';
import 'game.dart';
import 'session.dart';
import 'style.dart';

class LibraryView extends StatefulWidget {
  const LibraryView({super.key, required this.link});
  final PadLink link;
  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  PadLink get link => widget.link;
  RemoteCatalog get remote => link.remote!;
  final art = <String, Future<Uint8List>>{};
  String? task;
  double? ratio;
  String filter = 'Todas';

  @override
  void initState() {
    super.initState();
    link.addListener(changed);
    SystemChrome.setPreferredOrientations([]);
  }

  void changed() {
    if (!mounted) return;
    if (!link.connected || link.playing) {
      Navigator.of(
        context,
      ).popUntil((route) => route == ModalRoute.of(context));
      Navigator.pop(context);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    link.removeListener(changed);
    super.dispose();
  }

  void notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(String label, Future<void> Function() action) async {
    if (task != null) return;
    setState(() {
      task = label;
      ratio = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      notice(e.message);
    } on PlatformException catch (e) {
      notice(e.message ?? 'No se pudo abrir el archivo.');
    } catch (_) {
      notice('Se interrumpió el envío. Revisa la conexión con la TV.');
    } finally {
      if (mounted) setState(() => task = null);
    }
  }

  Future<void> pick([Game? game]) => run('Preparando archivos…', () async {
    final items = await link.withPicker(
      () => device.invokeListMethod<dynamic>('pick', game != null),
    );
    if (items == null) return;
    int done = 0;
    final errors = <String>[];
    try {
      for (final item in items) {
        if (!mounted || !link.connected) return;
        final title = game?.title ?? item['title'] as String;
        setState(() {
          task =
              'Enviando ${done + errors.length + 1}/${items.length} · $title';
          ratio = null;
        });
        try {
          final id =
              game?.id ??
              await remote.update(
                'add',
                title: title,
                upload: File(item['path']),
                progress: (value) {
                  if (mounted &&
                      (ratio == null || value - ratio! > .01 || value == 1)) {
                    setState(() => ratio = value);
                  }
                },
              );
          if (item['cover'] != null) {
            await remote.update('art', id: id, upload: File(item['cover']));
          }
          done++;
        } on FormatException catch (e) {
          errors.add('$title · ${e.message}');
        }
      }
    } finally {
      for (final item in items) {
        for (final path in [item['path'], item['cover']]) {
          if (path != null) {
            try {
              await File(path).delete();
            } on FileSystemException {
              /* Temporary file. */
            }
          }
        }
      }
    }
    notice(
      errors.isNotEmpty
          ? '$done enviados. ${errors.first}'
          : game == null
          ? 'Juegos enviados a la TV · $done'
          : 'Carátula actualizada',
    );
  });

  Future<void> edit(Game game) async {
    String title = game.title;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar título'),
        content: TextFormField(
          initialValue: game.title,
          maxLength: 80,
          autofocus: true,
          onChanged: (v) => title = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, title.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      await run('Guardando…', () async {
        await remote.update('edit', id: game.id, title: result);
      });
    }
  }

  Future<void> remove(Game game) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar de la TV'),
        content: Text(
          'Se borrarán la ROM y la carátula de «${game.title}» en la TV. El original del móvil se conserva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar', style: TextStyle(color: coral)),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await run('Eliminando…', () async {
        await remote.update('remove', id: game.id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final games = link.games
        .where(
          (g) =>
              filter == 'Todas' ||
              filter == g.system ||
              filter == 'Favoritos' && g.star,
        )
        .toList();
    return PopScope(
      canPop: task == null,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Biblioteca de la TV'),
          actions: [
            TextButton.icon(
              onPressed: task == null ? () => pick() : null,
              icon: const Icon(Icons.add),
              label: const Text('Enviar ROM'),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (task != null) ...[
                LinearProgressIndicator(value: ratio),
                Padding(padding: const EdgeInsets.all(8), child: Text(task!)),
              ],
              if (link.games.isNotEmpty)
                SizedBox(
                  height: 54,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final value in {
                        'Todas',
                        'Favoritos',
                        ...link.games.map((g) => g.system),
                      })
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(value),
                            selected: filter == value,
                            onSelected: (_) => setState(() => filter = value),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: games.isEmpty
                    ? Center(
                        child: Text(
                          link.games.isEmpty
                              ? 'Envía una ROM o un ZIP desde tu móvil.'
                              : 'Sin juegos en este filtro.',
                        ),
                      )
                    : ListView.builder(
                        itemCount: games.length,
                        itemBuilder: (_, i) {
                          final g = games[i];
                          final fallback = Icon(
                            Icons.videogame_asset_rounded,
                            color: accents[Profile.forGame(g).index % 4],
                            size: 32,
                          );
                          return ListTile(
                            selected: link.selected == g.id,
                            selectedTileColor: surface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 60,
                                height: 54,
                                child: g.art == null
                                    ? fallback
                                    : FutureBuilder<Uint8List>(
                                        future: art.putIfAbsent(
                                          g.art!,
                                          () => remote.art(g),
                                        ),
                                        builder: (_, s) => s.hasData
                                            ? Image.memory(
                                                s.data!,
                                                fit: BoxFit.cover,
                                                cacheWidth: 160,
                                                errorBuilder: (_, _, _) =>
                                                    fallback,
                                              )
                                            : fallback,
                                      ),
                              ),
                            ),
                            title: Text(
                              g.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              g.blocked
                                  ? '3DS · Requiere TV de 64 bits'
                                  : g.system,
                            ),
                            onTap: task != null
                                ? null
                                : () => link.choose(g.id),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Jugar',
                                  onPressed: task != null || g.blocked
                                      ? null
                                      : () {
                                          link.choose(g.id);
                                          link.play(true);
                                        },
                                  icon: const Icon(Icons.play_arrow),
                                ),
                                PopupMenuButton<String>(
                                  enabled: task == null,
                                  onSelected: (v) {
                                    switch (v) {
                                      case 'title':
                                        edit(g);
                                      case 'art':
                                        pick(g);
                                      case 'remove':
                                        remove(g);
                                      default:
                                        run('Actualizando…', () async {
                                          await remote.update(
                                            v,
                                            id: g.id,
                                            star: v == 'edit' ? !g.star : null,
                                          );
                                        });
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'title',
                                      child: Text('Editar título'),
                                    ),
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text(
                                        g.star
                                            ? 'Quitar de favoritos'
                                            : 'Marcar como favorito',
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'art',
                                      child: Text('Cambiar carátula'),
                                    ),
                                    if (g.art != null)
                                      const PopupMenuItem(
                                        value: 'clear',
                                        child: Text('Quitar carátula'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'remove',
                                      child: Text(
                                        'Eliminar de la TV',
                                        style: TextStyle(color: coral),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
