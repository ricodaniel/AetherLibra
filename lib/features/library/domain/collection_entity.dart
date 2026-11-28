import 'package:meta/meta.dart';

/// Etiqueta / carpeta virtual de la biblioteca.
@immutable
class CollectionEntity {
  const CollectionEntity({
    required this.id,
    required this.name,
    required this.createdAt,
    this.colorHex = '#26C6DA',
    this.bookCount = 0,
  });

  final String id;
  final String name;
  final String colorHex;
  final DateTime createdAt;
  final int bookCount;

  @override
  bool operator ==(Object other) =>
      other is CollectionEntity &&
      other.id == id &&
      other.name == name &&
      other.bookCount == bookCount;

  @override
  int get hashCode => Object.hash(id, name, bookCount);
}
