import 'package:flutter/material.dart';
import '../theme.dart';

class VoicePhraseCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String phraseText;
  final bool isActive;
  final VoidCallback onTest;
  final VoidCallback onEdit;
  final Color accentColor;

  const VoicePhraseCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.phraseText,
    required this.isActive,
    required this.onTest,
    required this.onEdit,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground,
        borderRadius: BorderRadius.circular(AppTheme.radiusL),
        border: Border.all(color: Colors.white.withOpacity(0.06), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title.toUpperCase(),
                style: AppTheme.bodySmall.copyWith(
                  color: accentColor,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const Spacer(),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTheme.inputBackground,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: Icon(Icons.mic, color: accentColor, size: 18),
                  onPressed: onEdit,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            subtitle,
            style: AppTheme.bodyLarge.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            title == 'Security Override'
                ? 'Deactivates an alert if triggered by mistake.'
                : 'When spoken, Alerto sends an immediate silent SOS.',
            style: AppTheme.bodySmall,
          ),
          const SizedBox(height: AppTheme.spacingM),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingM,
              vertical: AppTheme.spacingM,
            ),
            decoration: BoxDecoration(
              color: AppTheme.inputBackground,
              borderRadius: BorderRadius.circular(AppTheme.radiusM),
            ),
            child: Text(phraseText, style: AppTheme.bodyLarge),
          ),
          if (isActive) ...[
            const SizedBox(height: AppTheme.spacingS),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppTheme.successGreen,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppTheme.spacingS),
                Text(
                  'Phrase active & verified',
                  style: AppTheme.bodySmall.copyWith(
                    color: AppTheme.successGreen,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
