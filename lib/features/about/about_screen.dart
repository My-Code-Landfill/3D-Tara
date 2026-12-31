import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/eg_tema.dart';

/// 3DTARA Hakkında sekmesi: internet sitesi, katkıda bulunanlar, ürün bilgisi.
class AboutScreen extends StatelessWidget {
  final AppStrings s;

  const AboutScreen({super.key, required this.s});

  static const String websiteHost = 'muhendis.me';

  Future<void> _open(BuildContext context, Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    bool ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text(s.aboutOpenFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        EgBosluk.x4,
        EgBosluk.x4,
        EgBosluk.x4,
        EgBosluk.x12 + EgBosluk.x8,
      ),
      children: [
        _header(s.aboutWebsite, eg),
        _panel(
          eg,
          child: InkWell(
            borderRadius: BorderRadius.circular(EgYaricap.orta),
            onTap: () => _open(context, Uri.parse('https://$websiteHost')),
            child: Padding(
              padding: const EdgeInsets.all(EgBosluk.x3),
              child: Row(
                children: [
                  _iconBox(Icons.language, eg.accent, eg.accent),
                  const SizedBox(width: EgBosluk.x3),
                  Expanded(
                    child: Text(
                      websiteHost,
                      style: TextStyle(
                        color: eg.accentText,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(Icons.open_in_new, size: 20, color: eg.muted),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: EgBosluk.x6),
        _header(s.aboutContributors, eg),
        _panel(
          eg,
          child: Column(
            children: [
              _person(
                context,
                eg,
                role: s.aboutRoleMapEngineer,
                name: 'Erdem GÜNEŞ',
                email: 'erdem.gunes@muhendis.me',
              ),
              Divider(color: eg.border, height: 1),
              _person(
                context,
                eg,
                role: s.aboutRoleComputerEngineer,
                name: 'Ersin GÜNEŞ',
                email: 'ersin.gunes@muhendis.me',
              ),
            ],
          ),
        ),
        const SizedBox(height: EgBosluk.x6),
        _panel(
          eg,
          child: Padding(
            padding: const EdgeInsets.all(EgBosluk.x3),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.view_in_ar_outlined, color: eg.accent),
                  ),
                ),
                const SizedBox(width: EgBosluk.x3),
                Expanded(
                  child: Text(
                    s.aboutProductLine,
                    style: TextStyle(
                      color: eg.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _person(
    BuildContext context,
    EgRenkler eg, {
    required String role,
    required String name,
    required String email,
  }) {
    return Padding(
      padding: const EdgeInsets.all(EgBosluk.x3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: eg.bg,
            child: Icon(Icons.person_outline, color: eg.text2),
          ),
          const SizedBox(width: EgBosluk.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(role, style: TextStyle(color: eg.muted, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  name,
                  style: TextStyle(
                    color: eg.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: EgBosluk.x2),
                InkWell(
                  onTap: () =>
                      _open(context, Uri(scheme: 'mailto', path: email)),
                  child: Row(
                    children: [
                      Icon(Icons.mail_outline, size: 16, color: eg.muted),
                      const SizedBox(width: EgBosluk.x2),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: '${s.aboutEmail}: ',
                            style: TextStyle(color: eg.muted, fontSize: 13),
                            children: [
                              TextSpan(
                                text: email,
                                style: TextStyle(
                                  color: eg.accentText,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBox(IconData icon, Color fg, Color tint) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(EgYaricap.orta),
      ),
      child: Icon(icon, color: fg),
    );
  }

  Widget _header(String text, EgRenkler eg) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EgBosluk.x2),
      child: Text(
        text,
        style: TextStyle(
          color: eg.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _panel(EgRenkler eg, {required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: eg.surface,
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: eg.border),
      ),
      child: child,
    );
  }
}
