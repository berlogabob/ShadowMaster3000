import 'package:material_ui/material_ui.dart';

import '../design/design.dart';
import 'app_data.dart';
import 'place_icons.dart';
import 'places.dart';
import 'texts.dart';

/// Finds a place by name, street or coordinates. Closes with a [Place]; one of
/// the kind [PlaceKind.here] stands for the walker, wherever that is.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.data,
    required this.hint,
    this.offerHere = false,
  });
  final AppData data;
  final String hint;
  final bool offerHere;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final style = Theme.of(context).textTheme;
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    final saved = widget.data.favourites.all.where(widget.data.covers).toList();
    final typed = _query.text.trim().isNotEmpty;
    final found = typed
        ? widget.data.places
              .search(_query.text, favourites: saved)
              .where(widget.data.covers)
              .toList()
        : saved;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: style.bodyLarge,
          decoration: InputDecoration(
            hintText: widget.hint,
            border: InputBorder.none,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (typed && found.isNotEmpty) Navigator.pop(context, found.first);
          },
        ),
        actions: [
          if (typed)
            IconButton(
              tooltip: texts.clear,
              onPressed: () => setState(_query.clear),
              icon: const Icon(Icons.close),
            ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: ListView(
        children: [
          if (!typed && widget.offerHere)
            ListTile(
              leading: const Icon(Icons.my_location),
              title: Text(texts.myPlace),
              onTap: () => Navigator.pop(
                context,
                const Place(
                  name: '',
                  latitude: 0,
                  longitude: 0,
                  kind: PlaceKind.here,
                ),
              ),
            ),
          for (final place in found)
            ListTile(
              leading: Icon(
                saved.contains(place) ? Icons.bookmark : iconOf(place.kind),
              ),
              title: Text(texts.placeName(place)),
              subtitle: Text(
                place.kind == PlaceKind.spot
                    ? place.coordinates
                    : saved.contains(place)
                    ? (place.note.isEmpty ? texts.favourites : place.note)
                    : texts.kind(place.kind),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(context, place),
            ),
          if (typed && found.isEmpty) ListTile(title: Text(texts.nothingFound)),
          if (!typed || found.isEmpty)
            Padding(
              padding: const EdgeInsets.all(kSpace16),
              child: Text(
                texts.searchHint,
                style: style.bodyMedium?.copyWith(color: quiet),
              ),
            ),
        ],
      ),
    );
  }
}
