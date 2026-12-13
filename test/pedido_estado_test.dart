import 'package:flutter_test/flutter_test.dart';
import 'package:urban_signs_app/models/pedido.dart';

Pedido _conEstado(String estado) => Pedido.fromMap({'idPedido': 1, 'estadoPedido': estado});

void main() {
  test('FINALIZADO (estado real del backend) aparece como listo para entregar', () {
    final p = _conEstado('FINALIZADO');
    expect(p.listoParaEntrega, isTrue);
    expect(p.enProceso, isFalse);
    expect(p.entregado, isFalse);
  });

  test('PENDIENTE, EN_PROCESO y EN_TALLER cuentan como en proceso', () {
    for (final estado in ['PENDIENTE', 'EN_PROCESO', 'EN_TALLER']) {
      expect(_conEstado(estado).enProceso, isTrue, reason: estado);
      expect(_conEstado(estado).listoParaEntrega, isFalse, reason: estado);
    }
  });

  test('ENTREGADO cuenta como entregado', () {
    expect(_conEstado('ENTREGADO').entregado, isTrue);
    expect(_conEstado('ENTREGADO').listoParaEntrega, isFalse);
  });
}
