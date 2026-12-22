/// Institutional strings and build-time configuration.
abstract final class AppStrings {
  static const String appName = 'SIOT CONNECT';
  static const String appVersion = '2.0.0';
  static const String institution = 'Saraswati Institute of Technology, Kharghar';
  static const String mission = 'One Campus. One Platform. Complete Digital Management.';

  /// Override with:
  /// --dart-define=SIOT_API_BASE_URL=http://10.0.2.2:3000
  static const String apiBaseUrl = String.fromEnvironment(
    'SIOT_API_BASE_URL',
    defaultValue: 'http://localhost:3000',
  );

  /// 'remote' (default) uses the REST API; 'dev_local' uses an injected dev provider.
  static const String dataProvider = String.fromEnvironment(
    'SIOT_DATA_PROVIDER',
    defaultValue: 'remote',
  );
}
