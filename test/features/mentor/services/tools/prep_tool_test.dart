import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/mentor/services/tools/prep_tool.dart';
import 'package:studyking/core/utils/token_estimator.dart';

class _PrepTool extends PrepTool {
  _PrepTool(this.cpuClass);

  @override
  final PrepCpuClass cpuClass;
  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) => const TokenEstimate(input: 160, output: 40);
  @override
  PrepCategory get prepCategory => PrepCategory.lessonPrep;
  @override
  String get name => 'test';
  @override
  String get description => 'Test preparation';
  @override
  Map<String, dynamic> get parameters => const {};
  @override
  Future<void> execute(Map<String, dynamic> args) async {}
}

void main() {
  test('budget includes both input and output tokens', () {
    expect(_PrepTool(PrepCpuClass.heavy).estimateTokens({}).total, 200);
  });

  test('only light tasks default to offline execution', () {
    expect(_PrepTool(PrepCpuClass.light).needsNetwork, isFalse);
    expect(_PrepTool(PrepCpuClass.medium).needsNetwork, isTrue);
    expect(_PrepTool(PrepCpuClass.heavy).needsNetwork, isTrue);
  });
}
