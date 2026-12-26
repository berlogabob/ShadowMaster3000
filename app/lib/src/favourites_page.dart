import 'package:material_ui/material_ui.dart';

import '../design/design.dart';
import 'app_data.dart';
import 'place_files.dart';
import 'places.dart';
import 'texts.dart';

void tell(BuildContext context, String words, {SnackBarAction? action}) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(words),
          action: action,
          duration: Duration(seconds: action == null ? 3 : 6),
          persist: false,
        ),
      );

/// All saved places. Closes with the one to show on the map.
class FavouritesPage extends StatelessWidget {
  const FavouritesPage({super.key, required this.data});
  final AppData data;

  Future<void> _import(BuildContext context) async {
    final texts = Texts.of(context);
    String words;
    try {
      final bytes = await data.files.open();
      if (bytes == null) return;
      final places = readPlaces(bytes);
      words = texts.imported(data.favourites.addAll(places));
    } on Exception {
      words = texts.badFile;
    }
    if (context.mounted) tell(context, words);
  }

  Future<void> _export(BuildContext context, PlaceFormat format) async {
    final texts = Texts.of(context);
    String words;
    try {
      final done = await data.files.save(
        'ShadowMaster3000.${format.name}',
        writePlaces([
          for (final p in data.favourites.all)
            Place(
              name: texts.placeName(p),
              note: p.note,
              latitude: p.latitude,
              longitude: p.longitude,
            ),
        ], format),
        format.mimeType,
      );
      if (!done) return;
      words = texts.exported;
    } on Exception {
      words = texts.notExported;
    }
    if (context.mounted) tell(context, words);
  }

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    return ListenableBuilder(
      listenable: data.favourites,
      builder: (context, _) {
        final all = data.favourites.all;
        return Scaffold(
          appBar: AppBar(
            title: Text(texts.favourites),
            actions: [
              if (all.isNotEmpty)
                PopupMenuButton<PlaceFormat?>(
                  tooltip: texts.more,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      onTap: () => _import(context),
                      child: Text(texts.import),
                    ),
                    for (final (format, name) in const [
                      (PlaceFormat.kmz, 'KMZ'),
                      (PlaceFormat.gpx, 'GPX'),
                      (PlaceFormat.geojson, 'GeoJSON'),
                    ])
                      PopupMenuItem(
                        onTap: () => _export(context, format),
                        child: Text(texts.export(name)),
                      ),
                  ],
                ),
            ],
          ),
          body: all.isEmpty
              ? _Empty(onImport: () => _import(context))
              : ListView.builder(
                  itemCount: all.length,
                  itemBuilder: (context, i) => _row(context, texts, all[i]),
                ),
        );
      },
    );
  }

  Widget _row(BuildContext context, Texts texts, Place place) {
    final covered = data.covers(place);
    final second = [
      if (!covered) texts.outsideMap,
      if (place.note.isNotEmpty) place.note,
    ].join('. ');
    return ListTile(
      leading: const Icon(Icons.bookmark),
      title: Text(texts.placeName(place)),
      subtitle: second.isEmpty
          ? null
          : Text(second, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: texts.edit,
        onPressed: () => editPlace(context, data, place),
        icon: const Icon(Icons.edit),
      ),
      onTap: () => covered
          ? Navigator.pop(context, place)
          : editPlace(context, data, place),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onImport});
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(kSpace24),
        child: Column(
          children: [
            Icon(
              Icons.bookmark_border,
              size: kIconLarge,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: kSpace16),
            Text(texts.noFavourites, style: theme.textTheme.titleLarge),
            const SizedBox(height: kSpace8),
            Text(
              texts.noFavouritesHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: kSpace24),
            OutlinedButton(onPressed: onImport, child: Text(texts.import)),
          ],
        ),
      ),
    );
  }
}

/// Opens the form for a saved place. Returns the place as it is afterwards, or
/// null if it was deleted.
Future<Place?> editPlace(
  BuildContext context,
  AppData data,
  Place place,
) async {
  final texts = Texts.of(context);
  final edited = await Navigator.push<_Edited>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EditPage(place: place),
    ),
  );
  if (edited == null) return place;
  if (edited.place case final changed?) {
    data.favourites.replace(place, changed);
    return changed;
  }
  final at = data.favourites.remove(place);
  if (context.mounted) {
    tell(
      context,
      texts.deleted,
      action: SnackBarAction(
        label: texts.undo,
        onPressed: () => data.favourites.add(place, at: at),
      ),
    );
  }
  return null;
}

/// What the form was closed with. No place means delete it.
class _Edited {
  const _Edited(this.place);
  final Place? place;
}

class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.place});
  final Place place;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late final _name = TextEditingController(text: widget.place.name);
  late final _note = TextEditingController(text: widget.place.note);

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(
    context,
    _Edited(
      Place(
        name: _name.text.trim(),
        note: _note.text.trim(),
        latitude: widget.place.latitude,
        longitude: widget.place.longitude,
        kind: widget.place.kind,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(texts.editPlace),
        actions: [
          TextButton(onPressed: _save, child: Text(texts.save)),
          const SizedBox(width: kSpace8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(kSpace16),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: texts.name,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: kSpace16),
          TextField(
            controller: _note,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: texts.note,
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: kSpace16),
          Text(
            widget.place.coordinates,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: kSpace8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, const _Edited(null)),
              child: Text(texts.delete),
            ),
          ),
        ],
      ),
    );
  }
}
