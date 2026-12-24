import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/scanner.dart'
    show BarcodeCapture, BarcodeFormat, BarcodeScanner, ScannerController;
import 'package:qr_flutter/qr_flutter.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../services/sync_service.dart';
import '../state/providers.dart';

class SyncSectionView extends ConsumerStatefulWidget {
  const SyncSectionView({super.key});

  @override
  ConsumerState<SyncSectionView> createState() => _SyncSectionViewState();
}

class _SyncSectionViewState extends ConsumerState<SyncSectionView> {
  StreamSubscription<String>? _notifSub;

  @override
  void initState() {
    super.initState();
    final sync = ref.read(syncServiceProvider);
    _notifSub = sync.notificationStream.listen((msg) {
      if (mounted) _showSnack(msg);
    });
    if (sync.discoveryEnabled && !sync.isServerRunning) {
      unawaited(sync.startLocalNetworkServices());
    } else {
      unawaited(sync.refreshLocalIp());
    }
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    super.dispose();
  }

  void _showSnack(String message, {Color? bg}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: bg,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  IconData _platformIcon(String platform) {
    switch (platform.toLowerCase()) {
      case 'android':
      case 'ios':
        return Icons.smartphone_rounded;
      default:
        return Icons.computer_rounded;
    }
  }

  String _formatPin(String pin) {
    if (pin.length == 6) {
      return '${pin.substring(0, 3)} ${pin.substring(3)}';
    }
    return pin;
  }

  String _formatLastSync(DateTime? dt, AppLanguage lang) {
    if (dt == null) return AppStrings.t(lang, 'sync_never');
    final now = DateTime.now();
    final diff = now.difference(dt);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (diff.inMinutes < 1) return AppStrings.t(lang, 'sync_just_now');
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) {
      return AppStrings.syncTodayAt(lang, '$hh:$mm');
    }
    if (diff.inDays == 1) return AppStrings.syncYesterdayAt(lang, '$hh:$mm');
    if (diff.inDays < 7) return AppStrings.syncDaysAgo(lang, diff.inDays);
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$dd/$mo/${dt.year} $hh:$mm';
  }

  Future<void> _editThisDeviceName(
    SyncService sync,
    Color accent,
    AppLanguage lang,
  ) async {
    final controller = TextEditingController(text: sync.deviceName);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(AppStrings.t(lang, 'sync_this_device_name_title')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(
            hintText: AppStrings.t(lang, 'sync_this_device_name_hint'),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              AppStrings.t(lang, 'cancel'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(AppStrings.t(lang, 'save')),
          ),
        ],
      ),
    );
    if (saved != null && saved.trim().isNotEmpty) {
      await sync.setDeviceName(saved.trim());
    }
  }

  Future<void> _renamePairedDevice(
    SyncService sync,
    PairedDevice device,
    Color accent,
    AppLanguage lang,
  ) async {
    final controller = TextEditingController(text: device.nickname);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(AppStrings.t(lang, 'sync_rename_title')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(
            hintText: AppStrings.t(lang, 'sync_nickname_hint'),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              AppStrings.t(lang, 'cancel'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(AppStrings.t(lang, 'save')),
          ),
        ],
      ),
    );
    if (saved != null && saved.trim().isNotEmpty) {
      await sync.updatePairedDevice(device.copyWith(nickname: saved.trim()));
    }
  }

  Future<void> _confirmForgetDevice(
    SyncService sync,
    PairedDevice device,
    AppLanguage lang,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(AppStrings.t(lang, 'sync_unpair_title')),
        content: Text(AppStrings.syncForgetConfirm(lang, device.nickname)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              AppStrings.t(lang, 'cancel'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.t(lang, 'sync_unpair')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await sync.removePairedDevice(device.deviceId);
      _showSnack(AppStrings.t(lang, 'sync_unpaired_snack'));
    }
  }

  /// Diálogo del HOST: código aleatorio de 6 dígitos + QR pintado con CustomPaint (sin LayoutBuilder)
  Future<void> _openHostCodeDialog(
    SyncService sync,
    Color accent,
    AppLanguage lang,
  ) async {
    PairingInfo? info = await sync.startPairingSession();
    if (!mounted) return;
    if (info == null) {
      _showSnack(
        AppStrings.t(lang, 'sync_no_wifi_snack'),
        bg: Colors.redAccent,
      );
      return;
    }

    final initialCount = sync.pairedDevices.length;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return ListenableBuilder(
              listenable: sync,
              builder: (context, _) {
                final currentInfo = info!;
                final newlyPaired = sync.pairedDevices.length > initialCount;

                return Dialog(
                  backgroundColor: const Color(0xFF1E1E1E),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: Color(0xFF303030)),
                  ),
                  child: SizedBox(
                    width: 380,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.pin_outlined, color: accent),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  AppStrings.t(lang, 'sync_pairing_code_title'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: AppStrings.t(lang, 'close'),
                                icon: const Icon(Icons.close, color: Colors.white70),
                                onPressed: () => Navigator.pop(dialogCtx),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (newlyPaired)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: accent),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.check_circle, color: accent, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      AppStrings.t(lang, 'sync_paired_success'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Text(
                              AppStrings.t(lang, 'sync_host_instructions'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                            ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF121212),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.6),
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  AppStrings.t(lang, 'sync_code_6_valid'),
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SelectableText(
                                  _formatPin(currentInfo.pin),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: accent,
                                    fontFamily: 'monospace',
                                    fontSize: 34,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SizedBox(
                                width: 176,
                                height: 176,
                                child: CustomPaint(
                                  size: const Size.square(176),
                                  painter: QrPainter(
                                    data: currentInfo.toQrPayload(),
                                    version: QrVersions.auto,
                                    gapless: true,
                                    eyeStyle: const QrEyeStyle(
                                      eyeShape: QrEyeShape.square,
                                      color: Colors.black,
                                    ),
                                    dataModuleStyle: const QrDataModuleStyle(
                                      dataModuleShape: QrDataModuleShape.square,
                                      color: Colors.black,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141414),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF2B2B2B)),
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  AppStrings.t(lang, 'sync_local_address'),
                                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                                ),
                                SelectableText(
                                  '${currentInfo.ip}:${currentInfo.port}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.refresh, size: 17, color: Colors.white70),
                                label: Text(
                                  AppStrings.t(lang, 'sync_new_code'),
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                onPressed: () async {
                                  final regenerated = await sync.startPairingSession();
                                  if (regenerated != null) {
                                    setDialogState(() => info = regenerated);
                                  }
                                },
                              ),
                              TextButton.icon(
                                icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                                label: Text(
                                  AppStrings.t(lang, 'copy'),
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text:
                                          '${currentInfo.ip}:${currentInfo.port} | ${AppStrings.t(lang, 'sync_code_label')}: ${currentInfo.pin}',
                                    ),
                                  );
                                  _showSnack(AppStrings.t(lang, 'sync_copied_snack'));
                                },
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: Colors.black,
                                ),
                                onPressed: () => Navigator.pop(dialogCtx),
                                child: Text(
                                  AppStrings.t(lang, 'close'),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );

    sync.stopPairingSession();
  }

  /// Diálogo del CLIENTE: elige un dispositivo detectado en Wi-Fi, escanea QR o escribe IP
  Future<void> _openConnectFlow(
    SyncService sync,
    Color accent,
    AppLanguage lang,
  ) async {
    final choice = await showDialog<_ConnectChoice>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return ListenableBuilder(
          listenable: sync,
          builder: (context, _) {
            final nearby = sync.nearbyUnpairedPeers;
            return Dialog(
              backgroundColor: const Color(0xFF1E1E1E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Color(0xFF303030)),
              ),
              child: SizedBox(
                width: 400,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.devices_rounded, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              AppStrings.t(lang, 'sync_connect_device'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: AppStrings.t(lang, 'close'),
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.pop(dialogCtx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        AppStrings.t(lang, 'sync_connect_desc'),
                        style: const TextStyle(color: Colors.grey, fontSize: 12.5),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        AppStrings.t(lang, 'sync_found_wifi_upper'),
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (nearby.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141414),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF282828)),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  AppStrings.t(lang, 'sync_searching_wifi'),
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF141414),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF282828)),
                          ),
                          child: Column(
                            children: [
                              for (int i = 0; i < nearby.length; i++) ...[
                                if (i > 0) const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  leading: Icon(_platformIcon(nearby[i].platform), color: accent),
                                  title: Text(
                                    nearby[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${nearby[i].ip}:${nearby[i].port}',
                                    style: const TextStyle(color: Colors.grey, fontSize: 11.5),
                                  ),
                                  trailing: Icon(Icons.chevron_right, color: accent),
                                  onTap: () => Navigator.pop(
                                    dialogCtx,
                                    _ConnectChoice.peer(nearby[i]),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      if (Platform.isAndroid) ...[
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () =>
                              Navigator.pop(dialogCtx, const _ConnectChoice.scanQr()),
                          icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                          label: Text(
                            AppStrings.t(lang, 'sync_scan_qr'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF3E3E3E)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () =>
                            Navigator.pop(dialogCtx, const _ConnectChoice.manualIp()),
                        icon: Icon(Icons.lan_outlined, color: accent, size: 19),
                        label: Text(AppStrings.t(lang, 'sync_enter_ip_manually')),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (!mounted || choice == null) return;

    if (choice.selectedPeer != null) {
      final peer = choice.selectedPeer!;
      await _openEnterPinAndPairDialog(
        sync,
        accent,
        lang,
        ip: peer.ip,
        port: peer.port,
        suggestedName: peer.name,
      );
    } else if (choice.scanQr) {
      final scanned = await Navigator.of(context).push<_ScanOutcome>(
        MaterialPageRoute(
          builder: (_) => _QrScannerScreen(accent: accent, lang: lang),
        ),
      );
      if (!mounted || scanned == null) return;
      if (scanned.openManual) {
        await _openManualIpDialog(sync, accent, lang);
      } else if (scanned.pairingInfo != null) {
        await _openEnterPinAndPairDialog(
          sync,
          accent,
          lang,
          ip: scanned.pairingInfo!.ip,
          port: scanned.pairingInfo!.port,
          suggestedName: scanned.pairingInfo!.name,
        );
      }
    } else if (choice.manualIp) {
      await _openManualIpDialog(sync, accent, lang);
    }
  }

  Future<void> _openManualIpDialog(
    SyncService sync,
    Color accent,
    AppLanguage lang,
  ) async {
    final ipCtrl = TextEditingController();
    final portCtrl = TextEditingController(text: '45890');
    String? errorText;

    final target = await showDialog<({String ip, int port})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: Text(AppStrings.t(lang, 'sync_other_device_addr')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ipCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: AppStrings.t(lang, 'sync_ip_address'),
                    hintText: AppStrings.t(lang, 'sync_ip_hint'),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: portCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: AppStrings.t(lang, 'sync_port'),
                    hintText: '45890',
                  ),
                ),
                if (errorText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      errorText!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                AppStrings.t(lang, 'cancel'),
                style: const TextStyle(color: Colors.grey),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.black,
              ),
              onPressed: () {
                final ip = ipCtrl.text.trim();
                final port = int.tryParse(portCtrl.text.trim()) ?? 0;
                if (ip.isEmpty || port <= 0) {
                  setDialogState(
                    () => errorText = AppStrings.t(lang, 'sync_invalid_ip_port'),
                  );
                  return;
                }
                Navigator.pop(ctx, (ip: ip, port: port));
              },
              child: Text(AppStrings.t(lang, 'next_step')),
            ),
          ],
        ),
      ),
    );

    if (!mounted || target == null) return;
    await _openEnterPinAndPairDialog(
      sync,
      accent,
      lang,
      ip: target.ip,
      port: target.port,
      suggestedName: target.ip,
    );
  }

  /// Pide siempre el código de 6 dígitos que muestra el host y guarda las preferencias del vínculo
  Future<void> _openEnterPinAndPairDialog(
    SyncService sync,
    Color accent,
    AppLanguage lang, {
    required String ip,
    required int port,
    required String suggestedName,
  }) async {
    final pinCtrl = TextEditingController();
    final nickCtrl = TextEditingController(text: suggestedName);
    SyncDirection direction = SyncDirection.bidirectional;
    SyncAudioMode audioMode = SyncAudioMode.wifiFull;
    bool autoSync = true;
    bool syncNowAfterPair = true;
    bool isPairing = false;
    String? errorMsg;

    final paired = await showDialog<PairedDevice>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: const Color(0xFF1E1E1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF303030)),
          ),
          child: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lock_open_rounded, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          AppStrings.t(lang, 'sync_pin_dialog_title'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (!isPairing)
                        IconButton(
                          tooltip: AppStrings.t(lang, 'close'),
                          icon: const Icon(Icons.close, color: Colors.white70),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                    ],
                  ),
                  Text(
                    AppStrings.syncConnectingTo(lang, suggestedName, ip, port),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: pinCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: TextStyle(
                      color: accent,
                      fontFamily: 'monospace',
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 8,
                    ),
                    decoration: InputDecoration(
                      hintText: '000000',
                      hintStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.18),
                        letterSpacing: 8,
                      ),
                      filled: true,
                      fillColor: const Color(0xFF121212),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF333333)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: accent, width: 1.6),
                      ),
                    ),
                  ),
                  if (errorMsg != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        errorMsg!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                      ),
                    ),
                  const Divider(color: Color(0xFF2B2B2B)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nickCtrl,
                    decoration: InputDecoration(
                      labelText: AppStrings.t(lang, 'sync_save_nickname_label'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppStrings.t(lang, 'sync_default_direction'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<SyncDirection>(
                    initialValue: direction,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF282828),
                    items: [
                      DropdownMenuItem(
                        value: SyncDirection.bidirectional,
                        child: Text(
                          AppStrings.t(lang, 'sync_dir_bidirectional'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: SyncDirection.receiveOnly,
                        child: Text(
                          AppStrings.t(lang, 'sync_dir_receive'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: SyncDirection.sendOnly,
                        child: Text(
                          AppStrings.t(lang, 'sync_dir_send'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => direction = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppStrings.t(lang, 'sync_audio_files'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<SyncAudioMode>(
                    initialValue: audioMode,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF282828),
                    items: [
                      DropdownMenuItem(
                        value: SyncAudioMode.wifiFull,
                        child: Text(
                          AppStrings.t(lang, 'sync_audio_wifi_full_long'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: SyncAudioMode.cloudOnly,
                        child: Text(
                          AppStrings.t(lang, 'sync_audio_cloud_long'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => audioMode = v);
                    },
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      AppStrings.t(lang, 'sync_auto_sync'),
                      style: const TextStyle(fontSize: 13.5),
                    ),
                    value: autoSync,
                    onChanged: (v) => setDialogState(() => autoSync = v),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      AppStrings.t(lang, 'sync_now_after_pair'),
                      style: const TextStyle(fontSize: 13),
                    ),
                    value: syncNowAfterPair,
                    onChanged: (v) => setDialogState(() => syncNowAfterPair = v ?? true),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: isPairing ? null : () => Navigator.pop(ctx),
                        child: Text(
                          AppStrings.t(lang, 'cancel'),
                          style: const TextStyle(color: Colors.grey),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: isPairing
                            ? null
                            : () async {
                                final enteredPin = pinCtrl.text.trim();
                                if (enteredPin.length != 6) {
                                  setDialogState(
                                    () => errorMsg =
                                        AppStrings.t(lang, 'sync_enter_6_digits_error'),
                                  );
                                  return;
                                }
                                setDialogState(() {
                                  isPairing = true;
                                  errorMsg = null;
                                });
                                try {
                                  final dev = await sync.pairWithHost(
                                    ip: ip,
                                    port: port,
                                    pin: enteredPin,
                                    customNickname: nickCtrl.text.trim(),
                                    direction: direction,
                                    audioMode: audioMode,
                                    autoSync: autoSync,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx, dev);
                                } catch (e) {
                                  setDialogState(() {
                                    isPairing = false;
                                    errorMsg = e.toString().replaceFirst('Exception: ', '');
                                  });
                                }
                              },
                        child: isPairing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : Text(
                                AppStrings.t(lang, 'sync_connect_and_pair'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!mounted || paired == null) return;
    _showSnack(AppStrings.syncPairedWith(lang, paired.nickname));
    if (syncNowAfterPair) {
      await _runManualSync(sync, paired, lang);
    }
  }

  Future<void> _runManualSync(
    SyncService sync,
    PairedDevice device,
    AppLanguage lang,
  ) async {
    try {
      final result = await sync.syncWithPairedDevice(device);
      _showSnack(
        AppStrings.syncSyncedWith(lang, device.nickname, result.buildShortSummary()),
      );
    } catch (e) {
      _showSnack(
        e.toString().replaceFirst('Exception: ', ''),
        bg: Colors.redAccent,
      );
    }
  }

  Widget _buildCard(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF282828)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _buildSectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 6, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.grey,
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.9,
        ),
      ),
    );
  }

  Widget _buildPairedDeviceCard(
    SyncService sync,
    PairedDevice device,
    Color accent,
    AppLanguage lang,
  ) {
    final isOnline = sync.isDeviceOnline(device.deviceId);
    final isSyncingThis =
        sync.progress.isActive && sync.progress.peerDeviceId == device.deviceId;
    final canSync = !sync.progress.isActive && (isOnline || device.lastIp != null);

    return _buildCard([
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_platformIcon(device.platform), color: accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: isOnline
                              ? Colors.green.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: isOnline ? Colors.greenAccent : Colors.grey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isOnline
                                  ? AppStrings.t(lang, 'sync_online')
                                  : AppStrings.t(lang, 'sync_offline'),
                              style: TextStyle(
                                color: isOnline ? Colors.greenAccent : Colors.grey,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${AppStrings.t(lang, 'sync_last_sync_prefix')}: ${_formatLastSync(device.lastSyncedAt, lang)}'
                    '${device.lastSummary != null ? ' • ${device.lastSummary}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.grey, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              color: const Color(0xFF282828),
              icon: const Icon(Icons.more_vert, color: Colors.white70),
              onSelected: (value) {
                if (value == 'rename') {
                  _renamePairedDevice(sync, device, accent, lang);
                } else if (value == 'forget') {
                  _confirmForgetDevice(sync, device, lang);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rename',
                  child: Row(
                    children: [
                      const Icon(Icons.edit_outlined, size: 18, color: Colors.white),
                      const SizedBox(width: 10),
                      Text(AppStrings.t(lang, 'sync_rename_title')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'forget',
                  child: Row(
                    children: [
                      const Icon(Icons.link_off, size: 18, color: Colors.redAccent),
                      const SizedBox(width: 10),
                      Text(
                        AppStrings.t(lang, 'sync_unpair'),
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const Divider(height: 1, color: Color(0xFF242424)),
      SwitchListTile(
        dense: true,
        title: Text(
          AppStrings.t(lang, 'sync_auto_sync'),
          style: const TextStyle(fontSize: 14),
        ),
        subtitle: Text(
          AppStrings.t(lang, 'sync_auto_sync_sub'),
          style: const TextStyle(color: Colors.grey, fontSize: 11.5),
        ),
        value: device.autoSync,
        onChanged: (v) => sync.updatePairedDevice(device.copyWith(autoSync: v)),
      ),
      const Divider(height: 1, color: Color(0xFF242424)),
      ListTile(
        dense: true,
        title: Text(
          AppStrings.t(lang, 'sync_direction'),
          style: const TextStyle(fontSize: 13.5),
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF242424),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<SyncDirection>(
              value: device.direction,
              dropdownColor: const Color(0xFF282828),
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
              items: [
                DropdownMenuItem(
                  value: SyncDirection.bidirectional,
                  child: Text(AppStrings.t(lang, 'sync_dir_bidirectional')),
                ),
                DropdownMenuItem(
                  value: SyncDirection.receiveOnly,
                  child: Text(AppStrings.t(lang, 'sync_dir_receive')),
                ),
                DropdownMenuItem(
                  value: SyncDirection.sendOnly,
                  child: Text(AppStrings.t(lang, 'sync_dir_send')),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  sync.updatePairedDevice(device.copyWith(direction: v));
                }
              },
            ),
          ),
        ),
      ),
      const Divider(height: 1, color: Color(0xFF242424)),
      ListTile(
        dense: true,
        title: Text(
          AppStrings.t(lang, 'sync_audio_files'),
          style: const TextStyle(fontSize: 13.5),
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF242424),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<SyncAudioMode>(
              value: device.audioMode,
              dropdownColor: const Color(0xFF282828),
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
              items: [
                DropdownMenuItem(
                  value: SyncAudioMode.wifiFull,
                  child: Text(AppStrings.t(lang, 'sync_audio_wifi_full_short')),
                ),
                DropdownMenuItem(
                  value: SyncAudioMode.cloudOnly,
                  child: Text(AppStrings.t(lang, 'sync_audio_cloud_short')),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  sync.updatePairedDevice(device.copyWith(audioMode: v));
                }
              },
            ),
          ),
        ),
      ),
      const Divider(height: 1, color: Color(0xFF242424)),
      Padding(
        padding: const EdgeInsets.all(12),
        child: isSyncingThis
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          sync.progress.statusMessage,
                          style: TextStyle(
                            color: accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: sync.cancelActiveSync,
                        child: Text(
                          AppStrings.t(lang, 'cancel'),
                          style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: sync.progress.fraction,
                      minHeight: 5,
                      color: accent,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ],
              )
            : SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canSync ? accent : const Color(0xFF2A2A2A),
                    foregroundColor: canSync ? Colors.black : Colors.grey,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onPressed: canSync ? () => _runManualSync(sync, device, lang) : null,
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: Text(
                    AppStrings.t(lang, 'sync_now'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncServiceProvider);
    final settings = ref.watch(appSettingsProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([sync, settings]),
      builder: (context, _) {
        final accent = settings.accentColor;
        final lang = settings.language;
        final ipText = sync.localIp != null
            ? '${AppStrings.t(lang, 'sync_local_ip_prefix')}: ${sync.localIp}${sync.httpPort != null ? ':${sync.httpPort}' : ''}'
            : AppStrings.t(lang, 'sync_no_local_wifi');

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSectionHeader(AppStrings.t(lang, 'sync_this_device_upper')),
            _buildCard([
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _platformIcon(sync.currentPlatform),
                    color: accent,
                    size: 22,
                  ),
                ),
                title: Text(
                  sync.deviceName.isEmpty
                      ? AppStrings.t(lang, 'loading_dots')
                      : sync.deviceName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                subtitle: Text(
                  '$ipText • ${sync.isServerRunning ? AppStrings.t(lang, 'sync_listening') : AppStrings.t(lang, 'sync_inactive')}',
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: AppStrings.t(lang, 'sync_refresh_ip'),
                      icon: const Icon(Icons.refresh, color: Colors.white70, size: 20),
                      onPressed: sync.refreshLocalIp,
                    ),
                    IconButton(
                      tooltip: AppStrings.t(lang, 'sync_edit_name'),
                      icon: Icon(Icons.edit_outlined, color: accent, size: 20),
                      onPressed: () => _editThisDeviceName(sync, accent, lang),
                    ),
                  ],
                ),
              ),
            ]),
            _buildSectionHeader(AppStrings.t(lang, 'sync_pair_new_upper')),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _openHostCodeDialog(sync, accent, lang),
                      icon: const Icon(Icons.pin_outlined, size: 20),
                      label: Text(
                        AppStrings.t(lang, 'sync_show_code_qr'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFF3E3E3E)),
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _openConnectFlow(sync, accent, lang),
                      icon: Icon(Icons.devices_rounded, size: 20, color: accent),
                      label: Text(
                        AppStrings.t(lang, 'sync_connect_device'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (Platform.isWindows)
              Padding(
                padding: const EdgeInsets.only(bottom: 14, left: 4, right: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(Icons.info_outline, size: 14, color: Colors.grey),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppStrings.t(lang, 'sync_windows_private_network_hint'),
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            _buildSectionHeader(
              AppStrings.syncSavedDevicesHeader(lang, sync.pairedDevices.length),
            ),
            if (sync.pairedDevices.isEmpty)
              _buildCard([
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      const Icon(Icons.devices_other, color: Colors.white38, size: 34),
                      const SizedBox(height: 8),
                      Text(
                        AppStrings.t(lang, 'sync_no_devices_title'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppStrings.t(lang, 'sync_no_devices_desc'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ])
            else
              for (final dev in sync.pairedDevices)
                _buildPairedDeviceCard(sync, dev, accent, lang),
            _buildSectionHeader(AppStrings.t(lang, 'sync_local_net_settings_upper')),
            _buildCard([
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'sync_detect_on_open')),
                subtitle: Text(
                  AppStrings.t(lang, 'sync_detect_on_open_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: sync.discoveryEnabled,
                onChanged: sync.setDiscoveryEnabled,
              ),
              const Divider(height: 1, color: Color(0xFF242424)),
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'sync_notify_auto')),
                subtitle: Text(
                  AppStrings.t(lang, 'sync_notify_auto_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: sync.notifyOnAutoSync,
                onChanged: sync.setNotifyOnAutoSync,
              ),
            ]),
          ],
        );
      },
    );
  }
}

class _ConnectChoice {
  final OnlinePeer? selectedPeer;
  final bool scanQr;
  final bool manualIp;

  const _ConnectChoice._({
    this.selectedPeer,
    this.scanQr = false,
    this.manualIp = false,
  });

  factory _ConnectChoice.peer(OnlinePeer peer) => _ConnectChoice._(selectedPeer: peer);
  const _ConnectChoice.scanQr() : this._(scanQr: true);
  const _ConnectChoice.manualIp() : this._(manualIp: true);
}

class _ScanOutcome {
  final PairingInfo? pairingInfo;
  final bool openManual;

  const _ScanOutcome({this.pairingInfo, this.openManual = false});
}

class _QrScannerScreen extends StatefulWidget {
  final Color accent;
  final AppLanguage lang;

  const _QrScannerScreen({
    required this.accent,
    required this.lang,
  });

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  final ScannerController _controller =
      ScannerController(formats: {BarcodeFormat.qrCode});
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.text;
      if (raw.isEmpty) continue;
      final info = PairingInfo.tryParseQr(raw);
      if (info != null) {
        _handled = true;
        Navigator.of(context).pop(_ScanOutcome(pairingInfo: info));
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(AppStrings.t(lang, 'sync_scan_qr')),
      ),
      body: Stack(
        children: [
          BarcodeScanner(
            controller: _controller,
            onDetect: _onDetect,
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 32,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    AppStrings.t(lang, 'sync_point_qr_hint'),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xDD181818),
                    foregroundColor: Colors.white,
                    side: BorderSide(color: widget.accent),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                  onPressed: () {
                    Navigator.of(context).pop(const _ScanOutcome(openManual: true));
                  },
                  icon: Icon(Icons.keyboard, color: widget.accent, size: 18),
                  label: Text(AppStrings.t(lang, 'sync_enter_ip_short')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}