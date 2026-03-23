import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'payment_screen.dart';
import '../services/subscription_service.dart';
import '../theme/t.dart';

const _green   = Color(0xFF5B9E6E);
const _greenL  = Color(0xFFEDF7F0);
const _text1   = Color(0xFF1a2e24);
const _text2   = Color(0xFF64748b);
const _border  = Color(0xFFE2E8F0);

// ── Drug license upload screen (shown after login if missing) ──
class LicenseUploadScreen extends StatefulWidget {
  final bool canSkip;
  const LicenseUploadScreen({super.key, this.canSkip = false});

  @override
  State<LicenseUploadScreen> createState() => _LicenseUploadScreenState();
}

class _LicenseUploadScreenState extends State<LicenseUploadScreen> {
  final _licenseNumberCtrl = TextEditingController();
  Uint8List? _imageBytes;
  String? _imageName;
  bool _uploading = false;
  bool _uploaded  = false;
  String? _error;

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final file   = await picker.pickImage(source: source, imageQuality: 85, maxWidth: 1200);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() { _imageBytes = bytes; _imageName = file.name; _error = null; });
  }

  Future<void> _submit() async {
    final licNum = _licenseNumberCtrl.text.trim();
    if (licNum.isEmpty) { setState(() => _error = 'Enter your drug license number'); return; }
    if (_imageBytes == null) { setState(() => _error = 'Upload your drug license photo'); return; }

    setState(() { _uploading = true; _error = null; });
    try {
      // Upload image to Supabase Storage
      final imageUrl = await SubscriptionService.uploadLicenseImage(
          _imageBytes!, _imageName ?? 'license.jpg');

      // Save to profile
      await SubscriptionService.updateProfile({
        'drug_license_number': licNum,
        'drug_license_image':  imageUrl,
        'drug_license_status': 'pending', // Admin will verify via OCR
      });

      setState(() { _uploaded = true; _uploading = false; });
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() { _error = 'Upload failed: $e'; _uploading = false; });
    }
  }

  @override
  void dispose() { _licenseNumberCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8FAFB),
    appBar: AppBar(
      backgroundColor: Colors.white, elevation: 0,
      title: Text('Drug License Verification',
          style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: _text1)),
      leading: widget.canSkip ? const BackButton(color: _green) : const SizedBox.shrink(),
      actions: widget.canSkip ? [
        TextButton(onPressed: () => Navigator.pop(context),
            child: Text('Skip for now', style: GoogleFonts.nunito(color: _text2, fontSize: 13))),
      ] : null,
      bottom: PreferredSize(preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: _border)),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Info banner
        Container(padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _green.withOpacity(.25))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.verified_user_rounded, color: _green, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('License Required for Compliance', style: GoogleFonts.nunito(
                  fontSize: 13, fontWeight: FontWeight.w800, color: _text1)),
              const SizedBox(height: 4),
              Text('Upload your drug license to verify your pharmacy. '
                  'Our team will review it within 24 hours. You can continue using the app in the meantime.',
                  style: GoogleFonts.nunito(fontSize: 12, color: _text2, height: 1.5)),
            ])),
          ])),

        const SizedBox(height: 22),

        // License number input
        Text('DRUG LICENSE NUMBER', style: GoogleFonts.nunito(
            fontSize: 10.5, fontWeight: FontWeight.w800, color: _text2, letterSpacing: .6)),
        const SizedBox(height: 6),
        TextField(
          controller: _licenseNumberCtrl,
          textCapitalization: TextCapitalization.characters,
          style: GoogleFonts.nunito(fontSize: 14, color: _text1, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'e.g. DL-NGJ-131713',
            hintStyle: GoogleFonts.nunito(color: _text2.withOpacity(.5)),
            filled: true, fillColor: Colors.white,
            prefixIcon: const Icon(Icons.badge_outlined, size: 18, color: _text2),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _border)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _green, width: 1.5)),
          ),
        ),

        const SizedBox(height: 20),

        Text('LICENSE PHOTO', style: GoogleFonts.nunito(
            fontSize: 10.5, fontWeight: FontWeight.w800, color: _text2, letterSpacing: .6)),
        const SizedBox(height: 6),

        // Image preview or upload area
        if (_imageBytes != null)
          Stack(children: [
            ClipRRect(borderRadius: BorderRadius.circular(14),
                child: Image.memory(_imageBytes!, width: double.infinity, height: 200, fit: BoxFit.cover)),
            Positioned(top: 8, right: 8, child: GestureDetector(
              onTap: () => setState(() { _imageBytes = null; _imageName = null; }),
              child: Container(padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.close_rounded, color: Colors.white, size: 16)),
            )),
          ])
        else
          GestureDetector(
            onTap: () => _showImagePicker(),
            child: Container(
              width: double.infinity, height: 180,
              decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border, width: 1.5,
                    style: BorderStyle.solid)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 56, height: 56, decoration: BoxDecoration(
                    color: _greenL, borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.upload_file_rounded, size: 28, color: _green)),
                const SizedBox(height: 12),
                Text('Tap to upload license', style: GoogleFonts.nunito(
                    fontSize: 14, fontWeight: FontWeight.w700, color: _text1)),
                Text('Camera or gallery · JPG, PNG', style: GoogleFonts.nunito(
                    fontSize: 12, color: _text2)),
              ]),
            ),
          ),

        const SizedBox(height: 10),

        // Camera / Gallery buttons
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: () => _pickImage(ImageSource.camera),
            icon: const Icon(Icons.camera_alt_outlined, size: 16),
            label: Text('Camera', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 13)),
            style: OutlinedButton.styleFrom(foregroundColor: _green,
                side: BorderSide(color: _green.withOpacity(.4)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 11)),
          )),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(
            onPressed: () => _pickImage(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined, size: 16),
            label: Text('Gallery', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 13)),
            style: OutlinedButton.styleFrom(foregroundColor: _green,
                side: BorderSide(color: _green.withOpacity(.4)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 11)),
          )),
        ]),

        const SizedBox(height: 16),

        // OCR notice
        Container(padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFF59E0B).withOpacity(.3))),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFFF59E0B)),
            const SizedBox(width: 8),
            Expanded(child: Text(
                'OCR validation: we extract the license number from your photo and compare it with what you entered. Mismatches are flagged for admin review.',
                style: GoogleFonts.nunito(fontSize: 11.5, color: const Color(0xFF92400E), height: 1.4))),
          ])),

        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: T.red.withOpacity(.3))),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, size: 16, color: T.red), const SizedBox(width: 8),
              Expanded(child: Text(_error!, style: GoogleFonts.nunito(fontSize: 12, color: T.red))),
            ])),
        ],

        if (_uploaded) ...[
          const SizedBox(height: 12),
          Container(padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.check_circle_rounded, color: _green, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text('License uploaded! Under review within 24h.',
                  style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w600, color: _text1))),
            ])),
        ],

        const SizedBox(height: 24),

        SizedBox(width: double.infinity, child: ElevatedButton(
          onPressed: _uploading || _uploaded ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: _green, foregroundColor: Colors.white, elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: _uploading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text('Submit for Verification',
                  style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800)),
        )),
        const SizedBox(height: 32),
      ]),
    ),
  );

  void _showImagePicker() => showModalBottomSheet(
    context: context,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Upload License', style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: _text1)),
        const SizedBox(height: 16),
        ListTile(
          leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.camera_alt_rounded, color: _green)),
          title: Text('Take Photo', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
          subtitle: Text('Open camera', style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
          onTap: () { Navigator.pop(context); _pickImage(ImageSource.camera); }),
        ListTile(
          leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.photo_library_rounded, color: _green)),
          title: Text('Choose from Gallery', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
          subtitle: Text('Select existing photo', style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
          onTap: () { Navigator.pop(context); _pickImage(ImageSource.gallery); }),
        const SizedBox(height: 8),
      ]),
    ),
  );
}

// ── License banner widget (shown in app if license pending) ────
class LicenseBanner extends StatelessWidget {
  final VoidCallback onTap;
  const LicenseBanner({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B).withOpacity(.4)),
      ),
      child: Row(children: [
        const Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 20),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Drug License Required', style: GoogleFonts.nunito(
              fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xFF92400E))),
          Text('Tap to upload your drug license for compliance verification',
              style: GoogleFonts.nunito(fontSize: 11.5, color: const Color(0xFF92400E))),
        ])),
        const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFFF59E0B)),
      ]),
    ),
  );
}

// ── Feature gate widget (shown when feature requires Pro) ──────
class FeatureGate extends StatelessWidget {
  final Widget child;
  final AppFeature feature;
  final String featureName;
  const FeatureGate({super.key, required this.child, required this.feature, required this.featureName});

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: SubscriptionService.canAccess(feature),
    builder: (ctx, snap) {
      if (snap.data == true) return child;
      if (snap.connectionState == ConnectionState.waiting) return child;
      return _ProGate(featureName: featureName);
    },
  );
}

class _ProGate extends StatelessWidget {
  final String featureName;
  const _ProGate({required this.featureName});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(32), child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(width: 64, height: 64, decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF7C5CBF), Color(0xFF5B9E6E)]),
          borderRadius: BorderRadius.circular(18)),
          child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 32)),
      const SizedBox(height: 16),
      Text('Pro Feature', style: GoogleFonts.nunito(
          fontSize: 20, fontWeight: FontWeight.w800, color: const Color(0xFF1a2e24))),
      const SizedBox(height: 8),
      Text('$featureName requires a Pro subscription',
          style: GoogleFonts.nunito(fontSize: 13, color: const Color(0xFF64748b)),
          textAlign: TextAlign.center),
      const SizedBox(height: 20),
      ElevatedButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => const PaymentScreen(initialPlan: 'pro'))),
        style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF5B9E6E), foregroundColor: Colors.white, elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: Text('Upgrade to Pro · ₹100/mo',
            style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800)),
      ),
    ])),
  );
}
