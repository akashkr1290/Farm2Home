import 'package:edids_core/edids_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../photo.dart';
import '../../screens/egg_boxes.dart';

/// Pictures that customers see in the shop. Only the admin can open this and change them.
class ItemPicturesScreen extends StatefulWidget {
  const ItemPicturesScreen({super.key});

  @override
  State<ItemPicturesScreen> createState() => _ItemPicturesScreenState();
}

class _ItemPicturesScreenState extends State<ItemPicturesScreen> {
  final _view = GlobalKey<AsyncViewState<List<Product>>>();
  bool _missingOnly = false;
  int? _busy;

  Future<void> _change(Product p) async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(context.tr('pic.gallery')),
              onTap: () => Navigator.pop(c, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(context.tr('pic.camera')),
              onTap: () => Navigator.pop(c, ImageSource.camera),
            ),
            if (p.imageUrl != null)
              ListTile(
                leading: Icon(Icons.delete_outline, color: SoftColors.bad),
                title: Text(context.tr('pic.remove')),
                onTap: () => Navigator.pop(c, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final url = '/admin/products/${p.id}/picture';
    final photo = choice is ImageSource ? await takePhoto(context, source: choice, maxSide: 800) : null;
    if (!mounted || (choice is ImageSource && photo == null)) return;
    setState(() => _busy = p.id);
    final ok = await guard(context, () => photo == null ? context.api.delete(url) : context.api.upload(url, photo));
    if (!mounted) return;
    setState(() => _busy = null);
    if (ok == null) return;
    showSnack(context, context.tr('pic.saved'));
    _view.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('pic.title'))),
    body: AsyncView<List<Product>>(
      key: _view,
      load: () => context.api.getCached('/admin/products', (j) => asList(j, Product.fromJson)),
      isEmpty: (l) => l.isEmpty,
      builder: (context, all) {
        final missing = all.where((p) => p.imageUrl == null).toList();
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(
                spacing: 10,
                children: [
                  for (final (label, only) in [
                    ('${context.tr('pic.all')} ${all.length}', false),
                    ('${context.tr('pic.none')} ${missing.length}', true),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _missingOnly == only,
                      onSelected: (_) => setState(() => _missingOnly = only),
                    ),
                ],
              ),
            ),
            for (final p in _missingOnly ? missing : all) _row(context, p),
            Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline, color: SoftColors.goldDark),
                title: Text(context.tr('pic.adminOnly')),
                subtitle: Text(context.tr('pic.adminOnlyText')),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _row(BuildContext context, Product p) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox.square(dimension: 72, child: ItemPicture(p.name, p.imageUrl, egg: p.baseUnit == 'EGG')),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.localName(context.isHindi), style: Theme.of(context).textTheme.titleMedium),
                Text(
                  context.tr(p.imageUrl == null ? 'pic.notYet' : 'pic.has'),
                  style: TextStyle(color: SoftColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(0, 44)),
              padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
            ),
            onPressed: _busy == null ? () => _change(p) : null,
            icon: _busy == p.id
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.photo_camera, size: 18),
            label: Text(context.tr(p.imageUrl == null ? 'pic.add' : 'pic.change')),
          ),
        ],
      ),
    ),
  );
}
