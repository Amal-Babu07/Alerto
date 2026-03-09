import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import '../widgets/custom_button.dart';

class PhoneVerificationScreen extends StatefulWidget {
  const PhoneVerificationScreen({super.key});

  @override
  State<PhoneVerificationScreen> createState() =>
      _PhoneVerificationScreenState();
}

class _PhoneVerificationScreenState extends State<PhoneVerificationScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final String _selectedCountryCode = '+1';

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final digits = _phoneController.text.trim();
    if (digits.isEmpty) return;

    final fullPhone = '$_selectedCountryCode$digits';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('victim_phone', fullPhone);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Phone saved: $fullPhone'),
        backgroundColor: AppTheme.successGreen,
      ),
    );
  }

  void _useEmailInstead() {
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.all(AppTheme.spacingM),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back,
                        color: AppTheme.textPrimary,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: AppTheme.primaryGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.shield, size: 22, color: Colors.white),
              ),
              const SizedBox(height: AppTheme.spacingL),
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTheme.spacingL),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Enter your phone', style: AppTheme.heading1),
                      const SizedBox(height: AppTheme.spacingM),
                      Text(
                        'Alerto will keep your account secure with two-factor authentication.',
                        style: AppTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppTheme.spacingXL),
                      // Phone Input
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Country Code Selector
                          Container(
                            height: 56,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.spacingM,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.inputBackground,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusM,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '🇺🇸',
                                  style: TextStyle(fontSize: 24),
                                ),
                                const SizedBox(width: AppTheme.spacingS),
                                Text(
                                  _selectedCountryCode,
                                  style: AppTheme.bodyLarge,
                                ),
                                const SizedBox(width: AppTheme.spacingS),
                                const Icon(
                                  Icons.arrow_drop_down,
                                  color: AppTheme.textSecondary,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppTheme.spacingM),
                          // Phone Number Input
                          Expanded(
                            child: Container(
                              height: 56,
                              decoration: BoxDecoration(
                                color: AppTheme.inputBackground,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusM,
                                ),
                                border: Border.all(
                                  color: AppTheme.primaryBlue,
                                  width: 2,
                                ),
                              ),
                              child: TextField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                style: AppTheme.bodyLarge,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                decoration: InputDecoration(
                                  hintText: '(555) 000-0000',
                                  hintStyle: AppTheme.bodyLarge.copyWith(
                                    color: AppTheme.textSecondary,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: AppTheme.spacingM,
                                    vertical: AppTheme.spacingM,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingL),
                      // SMS Notice
                      Text(
                        'We\'ll send a code to verify your number. Carrier SMS rates may apply. By continuing, you agree to Alerto\'s Terms of Service.',
                        style: AppTheme.bodySmall,
                      ),
                      const SizedBox(height: AppTheme.spacingXXL),
                      // Illustration placeholder
                      Center(
                        child: Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            color: AppTheme.cardBackground.withOpacity(0.3),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.chat_bubble_outline,
                            size: 78,
                            color: AppTheme.primaryBlue.withOpacity(0.55),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Buttons
              Padding(
                padding: const EdgeInsets.all(AppTheme.spacingL),
                child: Column(
                  children: [
                    CustomButton(text: 'Send Code', onPressed: _sendCode),
                    const SizedBox(height: AppTheme.spacingL),
                    GestureDetector(
                      onTap: _useEmailInstead,
                      child: Text(
                        'Use email instead',
                        style: AppTheme.bodyMedium.copyWith(
                          color: AppTheme.primaryBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTheme.spacingL),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
