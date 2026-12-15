import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// Displays the bundled AR750 Creta GLB without a surrounding card or frame.
class Router3DModel extends StatelessWidget {
  const Router3DModel({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: width,
            height: width * 0.84,
            child: const ModelViewer(
              src: 'assets/models/ar750_creta.glb',
              alt: 'AR750 Creta router',
              backgroundColor: Colors.transparent,
              ar: false,
              cameraControls: true,
              disablePan: true,
              disableZoom: true,
              touchAction: TouchAction.none,
              autoRotate: true,
              autoRotateDelay: 900,
              rotationPerSecond: '8deg',
              interactionPrompt: InteractionPrompt.none,
              debugLogging: false,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'AR750 Creta',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFB9C8D1),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.45,
            ),
          ),
        ],
      ),
    );
  }
}
