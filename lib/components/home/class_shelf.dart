import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/binder_face.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/data/class_folders.dart';
import 'package:saber/data/routes.dart';

/// The binders of the classes on a single shelf, which scrolls sideways.
class ClassShelf extends StatelessWidget {
  const new({super.key, required this.classes});

  final ClassFolders classes;

  static const _binderWidth = 104.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SizedBox(
          height: _binderWidth / BinderFace.aspectRatio,
          child: ListView.separated(
            scrollDirection: .horizontal,
            padding: const .symmetric(horizontal: 16),
            itemCount: classes.covers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 20),
            itemBuilder: (context, i) {
              final MapEntry(key: name, value: cover) = classes.covers.entries
                  .elementAt(i);
              return SizedBox(
                width: _binderWidth,
                child: Semantics(
                  button: true,
                  child: GestureDetector(
                    onTap: () => context.go(
                      HomeRoutes.browseFilePath('${classes.parentPath}/$name'),
                    ),
                    child: BinderFace(name: name, cover: cover),
                  ),
                ),
              );
            },
          ),
        ),
        const ShelfBoard(),
      ],
    );
  }
}
