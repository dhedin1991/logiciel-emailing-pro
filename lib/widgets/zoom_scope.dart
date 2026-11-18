import 'package:flutter/material.dart';

/// Zoom de toute l'application (75 % à 150 %) : on agrandit ou réduit le rendu
/// et on informe les écrans de leur nouvelle taille « logique ».
class ZoomScope extends StatelessWidget {
  final double zoom;
  final Widget child;
  const ZoomScope({super.key, required this.zoom, required this.child});

  @override
  Widget build(BuildContext context) {
    if ((zoom - 1).abs() < 0.001) return child;
    return LayoutBuilder(
      builder: (context, c) {
        final mq = MediaQuery.of(context);
        final w = c.maxWidth / zoom;
        final h = c.maxHeight / zoom;
        // Ordre important : l'OverflowBox est AU-DESSUS du Transform. Avec l'ordre inverse, la boîte
        // qui reçoit les clics gardait la taille de l'écran alors que son contenu, plus grand quand
        // le zoom est inférieur à 100 %, la dépassait : les clics sur la partie droite et basse de
        // l'écran étaient alors ignorés (boutons « morts » en zoom réduit). Un Transform ne
        // vérifie pas ses propres limites, et son contenu a exactement la taille logique w × h.
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: w,
            maxWidth: w,
            minHeight: h,
            maxHeight: h,
            child: Transform.scale(
              scale: zoom,
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: mq.copyWith(
                  size: Size(w, h),
                  padding: mq.padding / zoom,
                  viewPadding: mq.viewPadding / zoom,
                  viewInsets: mq.viewInsets / zoom,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
