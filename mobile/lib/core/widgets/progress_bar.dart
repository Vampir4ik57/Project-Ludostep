import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class ProgressBar extends StatelessWidget
{
  final int currentStep;
  final int totalSteps;

  const ProgressBar({
    super.key,
    required this.currentStep,
    this.totalSteps = 6,
  });

  @override
  Widget build(BuildContext context)
  {
    return Row(
      children: List.generate(
        totalSteps,
        (index)
        {
          return Expanded(
            child: Container(
              height: 5,

              margin: EdgeInsets.only(
                right: index == totalSteps - 1 ? 0 : 6,
              ),

              decoration: BoxDecoration(
                color: index <= currentStep
                    ? AppColors.mint
                    : AppColors.progressBackground,

                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        },
      ),
    );
  }
}