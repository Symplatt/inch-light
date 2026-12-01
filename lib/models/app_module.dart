enum AppModule {
  todo('todo'),
  journal('journal'),
  calendar('calendar'),
  tools('tools'),
  settings('settings');

  const AppModule(this.id);

  // Keep stored IDs stable when renaming a module in code.
  final String id;

  static AppModule? fromId(String? id) =>
      values.where((module) => module.id == id).firstOrNull;
}
