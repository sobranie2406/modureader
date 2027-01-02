import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/calculator_input.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:math_expressions/math_expressions.dart';

import 'base_tool.dart';

class CalculatorTool
    extends RepositoryTool<CalculatorInput, Map<String, dynamic>> {
  CalculatorTool()
      : super(
          name: 'calculator',
          description:
              'Evaluate a plain arithmetic expression (+, -, *, /, ^; numbers only). Returns the expression and the result.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'expression': {
                'type': 'string',
                'description': 'Required. Arithmetic expression.',
              },
            },
            'required': ['expression'],
          },
          timeout: const Duration(seconds: 2),
        );

  @override
  CalculatorInput parseInput(Map<String, dynamic> json) {
    return CalculatorInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(CalculatorInput input) async {
    final expression = input.expression?.trim() ?? '';
    if (expression.isEmpty) {
      throw ArgumentError('Expression cannot be empty');
    }

    final result = _evaluateExpression(expression);
    return {
      'expression': expression,
      'result': result,
    };
  }

  @override
  bool shouldLogError(Object error) {
    return error is! TimeoutException;
  }

  String _evaluateExpression(String expression) {
    AnxLog.info('Evaluating expression: $expression');
    final parser = ShuntingYardParser();
    final parsed = parser.parse(expression);
    final evaluation = parsed.evaluate(EvaluationType.REAL, ContextModel());
    if (evaluation is num && evaluation != 0) {
      final rounded = _roundIfClose(evaluation.toDouble());
      return rounded.toString();
    }
    return evaluation.toString();
  }

  double _roundIfClose(double value) {
    const epsilon = 1e-10;
    final rounded = value.roundToDouble();
    return (value - rounded).abs() < epsilon ? rounded : value;
  }
}

final AiToolDefinition calculatorToolDefinition = AiToolDefinition(
  id: 'calculator',
  displayNameBuilder: (L10n l10n) => l10n.aiToolCalculatorName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolCalculatorDescription,
  build: (context) => CalculatorTool().tool,
);
