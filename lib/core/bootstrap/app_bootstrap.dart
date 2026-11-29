import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/env_config.dart';
import '../storage/hive_boxes.dart';

/// Initializes local Hive CE storage and Supabase PKCE client (if configured).
class AppBootstrap {
  static bool isSupabaseReady = false;

  static Future<void> initialize() async {
    await Hive.initFlutter();
    await HiveBoxes.openAll();

    if (EnvConfig.hasSupabaseConfig) {
      await Supabase.initialize(
        url: EnvConfig.supabaseUrl,
        publishableKey: EnvConfig.supabaseAnonKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      isSupabaseReady = true;
    }
  }
}
