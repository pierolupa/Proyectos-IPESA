import 'package:flutter/material.dart';

/// Colores del diseño "negro IPESA y verde": el negro del logo manda y el
/// verde marca lo que se toca. Un solo lugar para que todas las pantallas
/// usen exactamente los mismos tonos.
abstract final class Ipesa {
  static const negro = Color(0xFF111312);

  /// El verde de los botones y del corte de la barra. Encima va [negro]: el
  /// texto blanco no se leería.
  static const verde = Color(0xFF17D266);

  /// El verde para textos e íconos sobre blanco.
  static const verdeTexto = Color(0xFF0B7A37);
  static const verdeClaro = Color(0xFFD9F7E5);
  static const verdeBorde = Color(0xFFA9E6C2);
  static const fondo = Color(0xFFF1F2F1);
  static const superficie = Colors.white;
  static const texto = Color(0xFF111312);
  static const textoSuave = Color(0xFF5B625E);
  static const etiqueta = Color(0xFF3A403D);
  static const borde = Color(0xFFD3D7D4);
  static const segmento = Color(0xFFE3E6E4);
  static const suaveSobreNegro = Color(0xFFC9CFCB);

  static const mapaFondo = Color(0xFFE3E6E4);

  static const fuenteTitulos = 'IpesaTitulos';
  static const fuenteTexto = 'IpesaTexto';

  static const radio = 4.0;

  static const sombraSuave = [
    BoxShadow(color: Color(0x0F111312), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static TextStyle titulo(double size, {Color color = negro}) => TextStyle(
    fontFamily: fuenteTitulos,
    fontSize: size,
    fontWeight: FontWeight.w800,
    color: color,
  );
}

ThemeData buildAppTheme() {
  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: Ipesa.negro,
        brightness: Brightness.light,
      ).copyWith(
        primary: Ipesa.negro,
        onPrimary: Colors.white,
        secondary: Ipesa.verdeTexto,
        onSecondary: Colors.white,
        secondaryContainer: Ipesa.verdeClaro,
        onSecondaryContainer: Ipesa.negro,
        surface: Ipesa.fondo,
        onSurface: Ipesa.texto,
        onSurfaceVariant: Ipesa.textoSuave,
        outline: Ipesa.borde,
        outlineVariant: Ipesa.borde,
      );

  final radioCampo = BorderRadius.circular(Ipesa.radio);
  final esquinas = RoundedRectangleBorder(borderRadius: radioCampo);
  const titulos = TextStyle(fontFamily: Ipesa.fuenteTitulos);

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    fontFamily: Ipesa.fuenteTexto,
    scaffoldBackgroundColor: Ipesa.fondo,
    visualDensity: VisualDensity.standard,

    appBarTheme: AppBarTheme(
      backgroundColor: Ipesa.negro,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: Ipesa.titulo(18, color: Colors.white),
    ),

    textTheme: TextTheme(
      headlineMedium: titulos.copyWith(
        fontWeight: FontWeight.w800,
        color: Ipesa.negro,
      ),
      headlineSmall: titulos.copyWith(
        fontWeight: FontWeight.w800,
        color: Ipesa.negro,
      ),
      titleLarge: titulos.copyWith(
        fontWeight: FontWeight.w800,
        color: Ipesa.negro,
      ),
      titleMedium: titulos.copyWith(fontWeight: FontWeight.w700),
      labelLarge: const TextStyle(
        fontWeight: FontWeight.w600,
        color: Ipesa.etiqueta,
      ),
      bodyLarge: const TextStyle(fontSize: 16),
      bodyMedium: const TextStyle(fontSize: 15),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      hintStyle: const TextStyle(color: Color(0xFF6B726E)),
      border: OutlineInputBorder(
        borderRadius: radioCampo,
        borderSide: const BorderSide(color: Ipesa.borde, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radioCampo,
        borderSide: const BorderSide(color: Ipesa.borde, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radioCampo,
        borderSide: const BorderSide(color: Ipesa.negro, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radioCampo,
        borderSide: BorderSide(color: colorScheme.error, width: 1.5),
      ),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Ipesa.verde,
        foregroundColor: Ipesa.negro,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: esquinas,
        textStyle: const TextStyle(
          fontFamily: Ipesa.fuenteTitulos,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Ipesa.negro,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: esquinas,
        side: const BorderSide(color: Ipesa.negro, width: 1.5),
        textStyle: const TextStyle(
          fontFamily: Ipesa.fuenteTitulos,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Ipesa.negro,
        textStyle: const TextStyle(
          fontFamily: Ipesa.fuenteTexto,
          fontWeight: FontWeight.w600,
          fontSize: 16,
        ),
      ),
    ),

    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Ipesa.negro,
      foregroundColor: Colors.white,
      shape: esquinas,
      extendedTextStyle: const TextStyle(
        fontFamily: Ipesa.fuenteTitulos,
        fontWeight: FontWeight.w700,
        fontSize: 16,
      ),
    ),

    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      margin: EdgeInsets.zero,
    ),

    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    ),

    chipTheme: ChipThemeData(
      shape: esquinas,
      side: const BorderSide(color: Ipesa.borde),
      backgroundColor: Colors.white,
      selectedColor: Ipesa.verdeClaro,
      labelStyle: const TextStyle(
        fontFamily: Ipesa.fuenteTexto,
        color: Ipesa.texto,
        fontWeight: FontWeight.w600,
      ),
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Ipesa.verdeTexto : null,
      ),
    ),

    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Ipesa.verdeClaro,
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(
          fontFamily: Ipesa.fuenteTexto,
          fontWeight: FontWeight.w600,
          fontSize: 10.5,
          letterSpacing: -.2,
        ),
      ),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: esquinas,
      titleTextStyle: Ipesa.titulo(20),
    ),

    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
    ),

    popupMenuTheme: PopupMenuThemeData(color: Colors.white, shape: esquinas),

    dividerTheme: const DividerThemeData(color: Ipesa.borde, space: 32),

    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Ipesa.texto,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
    ),
  );
}
