import '../../../market_data/domain/entities/market_symbol.dart';
import '../entities/chart_workspace.dart';

abstract interface class WorkspaceRepository {
  Future<ChartWorkspace> loadWorkspace(MarketSymbol symbol);
  Future<void> saveLocalImmediate(ChartWorkspace workspace);
  Future<ChartWorkspace> syncToCloudIfChanged(ChartWorkspace workspace);
  Future<void> syncDirtyWorkspaces();
  Future<List<String>> migrateGuestToCloud();
}
