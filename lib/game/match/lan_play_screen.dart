import 'package:flutter/material.dart';

import '../network/lan_match.dart';

/// Local hotspot play (plan: four real devices without internet; one device
/// hosts and the others connect to it). Pops with the server URL to use.
class LanPlayScreen extends StatefulWidget {
  const LanPlayScreen({super.key, this.hostName});

  final String? hostName;

  @override
  State<LanPlayScreen> createState() => _LanPlayScreenState();
}

class _LanPlayScreenState extends State<LanPlayScreen> {
  bool _busy = false;
  String? _status;
  List<LanHostInfo> _found = const [];

  Future<void> _host() async {
    setState(() {
      _busy = true;
      _status = 'جارٍ تشغيل الاستضافة…';
    });
    try {
      await LanMatchHost.instance.start(name: widget.hostName);
      if (!mounted) return;
      Navigator.of(context).pop(LanMatchHost.instance.localUrl);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = 'تعذر تشغيل الاستضافة: $error';
        });
      }
    }
  }

  Future<void> _stop() async {
    await LanMatchHost.instance.stop();
    if (mounted) setState(() => _status = 'توقفت الاستضافة');
  }

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _found = const [];
      _status = 'جارٍ البحث عن مباريات على نفس الشبكة…';
    });
    final found = await LanDiscovery.scan();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _found = found;
      _status = found.isEmpty
          ? 'لم يتم العثور على مباراة. تأكد أنك متصل بنفس نقطة الاتصال وأن المضيف بدأ الاستضافة.'
          : 'اختر المباراة، ثم أدخل رمز الغرفة من المضيف واضغط انضمام.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final host = LanMatchHost.instance;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('اللعب المحلي (Hotspot)')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              '1. المضيف يشغّل نقطة الاتصال (Hotspot) على هاتفه ويضغط «استضافة»، ثم ينشئ غرفة.\n'
              '2. اللاعبون الآخرون يتصلون بنفس نقطة الاتصال، يضغطون «بحث»، يختارون المباراة ويدخلون رمز الغرفة.\n'
              'لا يحتاج اللعب المحلي إلى إنترنت.',
              style: TextStyle(height: 1.6),
            ),
            const SizedBox(height: 16),
            if (!host.isRunning)
              FilledButton.icon(
                key: const ValueKey('lan-host'),
                onPressed: _busy ? null : _host,
                icon: const Icon(Icons.wifi_tethering),
                label: const Text('استضافة على هذا الجهاز'),
              )
            else ...[
              Text(
                'الاستضافة تعمل. عنوان هذا الجهاز للآخرين: ${host.joinUrl ?? 'شغّل نقطة الاتصال'}',
                textDirection: TextDirection.rtl,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(host.localUrl),
                    child: const Text('متابعة لإنشاء الغرفة'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('lan-stop'),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('إيقاف الاستضافة'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('lan-scan'),
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.radar),
              label: const Text('بحث عن مباراة قريبة'),
            ),
            if (_status != null) ...[
              const SizedBox(height: 10),
              Text(_status!, key: const ValueKey('lan-status')),
            ],
            for (final found in _found)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.router),
                  title: Text(found.name ?? 'مباراة قريبة'),
                  subtitle: Text(found.url, textDirection: TextDirection.ltr),
                  onTap: () => Navigator.of(context).pop(found.url),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
