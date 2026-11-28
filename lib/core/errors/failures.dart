/// Jerarquía de errores de dominio. Las capas `data/` traducen excepciones de
/// plataforma a estas clases para que la UI nunca dependa de detalles nativos.
sealed class Failure implements Exception {
  const Failure(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message${cause == null ? '' : ' ($cause)'}';
}

final class StorageFailure extends Failure {
  const StorageFailure(super.message, [super.cause]);
}

final class UnsupportedFormatFailure extends Failure {
  const UnsupportedFormatFailure(super.message, [super.cause]);
}

final class DocumentFailure extends Failure {
  const DocumentFailure(super.message, [super.cause]);
}

final class IntegrityFailure extends Failure {
  const IntegrityFailure(super.message, [super.cause]);
}

final class SyncFailure extends Failure {
  const SyncFailure(super.message, [super.cause]);
}

final class SecurityFailure extends Failure {
  const SecurityFailure(super.message, [super.cause]);
}

final class ExportFailure extends Failure {
  const ExportFailure(super.message, [super.cause]);
}
