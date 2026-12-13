import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../services/api_exception.dart';
import '../../controllers/pedidos_controller.dart';
import '../../models/pedido.dart';
import '../../services/image_service.dart';
import '../../services/location_service.dart';

class RegistrarEntregaSheet extends StatefulWidget {
  const RegistrarEntregaSheet({super.key, required this.pedido});

  final Pedido pedido;

  static Future<bool?> show(BuildContext context, Pedido pedido) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141718),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RegistrarEntregaSheet(pedido: pedido),
    );
  }

  @override
  State<RegistrarEntregaSheet> createState() => _RegistrarEntregaSheetState();
}

class _RegistrarEntregaSheetState extends State<RegistrarEntregaSheet> {
  final _observacionCtrl = TextEditingController();

  /// Fotos de evidencia (como máximo [_maxFotos]).
  static const _maxFotos = 5;
  final List<XFile> _fotos = [];

  /// Error visible dentro de la hoja (un SnackBar quedaría detrás de ella).
  String? _error;
  Position? _posicion;
  bool _obteniendoGps = false;
  String? _gpsError;

  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _obtenerUbicacion();
  }

  @override
  void dispose() {
    _observacionCtrl.dispose();
    super.dispose();
  }

  Future<void> _obtenerUbicacion() async {
    setState(() {
      _obteniendoGps = true;
      _gpsError = null;
    });

    try {
      final locService = context.read<LocationService>();
      final pos = await locService.currentPosition();
      if (mounted) {
        setState(() {
          _posicion = pos;
          _obteniendoGps = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _gpsError = e
              .toString()
              .replaceAll('Exception: ', '')
              .replaceAll('StateError: ', '');
          _obteniendoGps = false;
        });
      }
    }
  }

  Future<void> _capturarFoto(ImageSource source) async {
    final restantes = _maxFotos - _fotos.length;
    if (restantes <= 0) return;
    final imageService = context.read<ImageService>();
    try {
      final nuevas = source == ImageSource.camera
          ? [?await imageService.pickCamera()]
          : await imageService.pickGallery(limit: restantes);
      if (nuevas.isNotEmpty && mounted) {
        setState(() {
          _fotos.addAll(nuevas.take(restantes));
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              'No se pudo abrir la cámara o la galería. Revisa los permisos de la app.',
        );
      }
    }
  }

  Future<void> _confirmarEntrega() async {
    if (_fotos.isEmpty) {
      setState(
        () => _error =
            'Toma al menos una fotografía de evidencia de la entrega o instalación.',
      );
      return;
    }

    setState(() {
      _enviando = true;
      _error = null;
    });

    try {
      final controller = context.read<PedidosController>();
      final messenger = ScaffoldMessenger.of(context);

      await controller.registrarEntrega(
        idPedido: widget.pedido.idPedido,
        fotos: List.of(_fotos),
        latitud: _posicion?.latitude,
        longitud: _posicion?.longitude,
        observacion: _observacionCtrl.text.trim().isNotEmpty
            ? _observacionCtrl.text.trim()
            : 'Entrega física completada.',
      );

      if (mounted) {
        Navigator.pop(context, true);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Entrega registrada correctamente.'),
            backgroundColor: Color(0xFF00C853),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = ApiException.mensajeDe(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Asa de arrastre
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Título
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Registrar Entrega / Colocación',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Pedido #${widget.pedido.idPedido} · ${widget.pedido.nombreCliente}',
                        style: const TextStyle(
                          color: Color(0xFFFFC400),
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 1. Evidencia Fotográfica (Cámara / Galería)
            const Text(
              '1. FOTOGRAFÍA DE EVIDENCIA (OBLIGATORIA)',
              style: TextStyle(
                color: Color(0xFFA0A7A7),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),

            if (_fotos.isEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 24,
                  horizontal: 16,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2223),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF333A3C)),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.camera_alt_outlined,
                      size: 48,
                      color: Color(0xFFFFC400),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Toma una o varias fotografías del letrero instalado o entregado (máximo $_maxFotos)',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFD2D7D7), fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    _botonesFoto(),
                  ],
                ),
              ),
            ] else ...[
              SizedBox(
                height: 110,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _fotos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => _miniatura(i),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '${_fotos.length} de $_maxFotos fotos',
                    style: const TextStyle(
                      color: Color(0xFFA0A7A7),
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  if (_fotos.length < _maxFotos) _botonesFoto(compacto: true),
                ],
              ),
            ],

            const SizedBox(height: 16),

            // 2. Georreferenciación GPS
            const Text(
              '2. UBICACIÓN GPS DEL MONTAJE',
              style: TextStyle(
                color: Color(0xFFA0A7A7),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF1E2223),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E3537)),
              ),
              child: Row(
                children: [
                  Icon(
                    _posicion != null
                        ? Icons.my_location
                        : Icons.location_searching,
                    color: _posicion != null
                        ? const Color(0xFF00E676)
                        : const Color(0xFFFFC400),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_obteniendoGps) ...[
                          const Text(
                            'Detectando coordenadas satelitales...',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ] else if (_posicion != null) ...[
                          Text(
                            'Lat: ${_posicion!.latitude.toStringAsFixed(6)}, Lng: ${_posicion!.longitude.toStringAsFixed(6)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                          const Text(
                            'Ubicación capturada con éxito',
                            style: TextStyle(
                              color: Color(0xFF00E676),
                              fontSize: 11,
                            ),
                          ),
                        ] else ...[
                          Text(
                            _gpsError ?? 'Sin coordenadas GPS',
                            style: const TextStyle(
                              color: Colors.orange,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _obteniendoGps ? null : _obtenerUbicacion,
                    icon: const Icon(
                      Icons.refresh,
                      size: 20,
                      color: Color(0xFFFFC400),
                    ),
                    tooltip: 'Recalcular GPS',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 3. Aviso de pago pendiente (sin montos: el cobro lo gestiona oficina)
            if (widget.pedido.tieneSaldoPendiente) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC400).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFFFC400).withValues(alpha: 0.5),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: Color(0xFFFFC400),
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Este pedido tiene un pago pendiente con oficina. Si no se puede confirmar la entrega, comunícate con oficina.',
                        style: TextStyle(color: Colors.white, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 4. Observaciones
            const Text(
              '3. OBSERVACIONES DEL MONTAJE (OPCIONAL)',
              style: TextStyle(
                color: Color(0xFFA0A7A7),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _observacionCtrl,
              maxLines: 2,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: const InputDecoration(
                hintText:
                    'Ej. Instalado en segundo piso con anclajes metálicos, cliente satisfecho.',
              ),
            ),
            const SizedBox(height: 20),

            if (_error != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Botón de Envío
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: _enviando ? null : _confirmarEntrega,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFC400),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _enviando
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline, size: 20),
                label: Text(
                  _enviando
                      ? 'Subiendo Evidencia...'
                      : 'Confirmar y Finalizar Entrega',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _botonesFoto({bool compacto = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: _enviando ? null : () => _capturarFoto(ImageSource.camera),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFFC400),
            foregroundColor: Colors.black,
            visualDensity: compacto ? VisualDensity.compact : null,
          ),
          icon: const Icon(Icons.photo_camera, size: 18),
          label: Text(
            compacto ? 'Otra foto' : 'Tomar Foto',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _enviando
              ? null
              : () => _capturarFoto(ImageSource.gallery),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFF4A5254)),
            visualDensity: compacto ? VisualDensity.compact : null,
          ),
          icon: const Icon(Icons.photo_library, size: 18),
          label: const Text('Galería'),
        ),
      ],
    );
  }

  Widget _miniatura(int i) {
    final foto = _fotos[i];
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 110,
            height: 110,
            child: kIsWeb
                ? Image.network(foto.path, fit: BoxFit.cover)
                : Image.file(File(foto.path), fit: BoxFit.cover),
          ),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: InkWell(
            onTap: _enviando ? null : () => setState(() => _fotos.removeAt(i)),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                color: Colors.black87,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 16, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}
