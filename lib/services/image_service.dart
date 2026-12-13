import 'package:image_picker/image_picker.dart';

class ImageService {
  ImageService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<XFile?> pickCamera() => _picker.pickImage(
    source: ImageSource.camera,
    imageQuality: 82,
    maxWidth: 1800,
  );

  /// Varias fotos de la galería (como máximo [limit]).
  Future<List<XFile>> pickGallery({int limit = 5}) async {
    if (limit <= 1) {
      final foto = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 82,
        maxWidth: 1800,
      );
      return foto == null ? [] : [foto];
    }
    final fotos = await _picker.pickMultiImage(
      imageQuality: 82,
      maxWidth: 1800,
      limit: limit,
    );
    return fotos.take(limit).toList();
  }
}
