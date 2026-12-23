import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/command_form_values.dart';

void main(){
  test('valores estruturados preexistentes continuam JSON válido no formulário',(){
    expect(jsonDecode(commandFieldText({'nome':'Aula','dias':[1,2]})),{'nome':'Aula','dias':[1,2]});
    expect(jsonDecode(commandFieldText(['texto com espaço',2])),['texto com espaço',2]);
    expect(commandFieldText(null),'');
    expect(commandFieldText(12),'12');
  });
}
