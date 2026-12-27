import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/football_data_api.dart';

final liveSportsProvider =
    FutureProvider<List<FootballMatch>>((ref) async {

  final matches = await FootballDataApi.matches();

  return matches;
});