import 'package:flutter/material.dart';

import 'core/storage/app_store.dart';
import 'core/theme/eg_tema.dart';
import 'features/dashboard/dashboard_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Tara3DApp());
}

class Tara3DApp extends StatefulWidget {
  final AppStore? store;
  final bool loadFromDiskOnStart;

  const Tara3DApp({
    super.key,
    this.store,
    this.loadFromDiskOnStart = true,
  });

  @override
  State<Tara3DApp> createState() => _Tara3DAppState();
}

class _Tara3DAppState extends State<Tara3DApp> {
  late final AppStore _store;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? AppStore();
    if (widget.loadFromDiskOnStart) {
      _store.loadFromDisk();
    }
  }

  @override
  void dispose() {
    if (widget.store == null) {
      _store.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final palette = _store.settings.paletteId;
        return MaterialApp(
          title: '3DTARA',
          debugShowCheckedModeBanner: false,
          theme: EgTema.build(Brightness.light, palette: palette),
          darkTheme: EgTema.build(Brightness.dark, palette: palette),
          themeMode: _store.settings.themeMode,
          home: DashboardScreen(store: _store),
        );
      },
    );
  }
}
