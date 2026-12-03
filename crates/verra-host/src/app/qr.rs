use gpui_kit::prelude::*;
use gpui_kit::*;

/// A QR code on a white card, drawn module by module.
pub fn qr(text: &str, side: f32) -> impl IntoElement {
    let modules = qrcode::QrCode::new(text.as_bytes()).ok().map(|code| {
        let n = code.width();
        let dark: Vec<bool> = code.to_colors().into_iter().map(|c| c == qrcode::Color::Dark).collect();
        (n, dark)
    });
    div().size(px(side)).flex_none().rounded(px(14.)).bg(white()).p(px(12.)).child(
        canvas(
            |_, _, _| {},
            move |bounds, _, window, _| {
                let Some((n, dark)) = &modules else { return };
                // Whole pixels per module, centred, so there are no seams.
                let cell = (f32::from(bounds.size.width) / *n as f32).floor().max(1.);
                let offset = (f32::from(bounds.size.width) - cell * *n as f32) / 2.;
                let ink: Hsla = rgb(0x0b0b0d).into();
                for (i, on) in dark.iter().enumerate() {
                    if *on {
                        let (x, y) = ((i % n) as f32, (i / n) as f32);
                        let origin = point(bounds.origin.x + px(offset + x * cell), bounds.origin.y + px(offset + y * cell));
                        window.paint_quad(fill(Bounds::new(origin, size(px(cell), px(cell))), ink));
                    }
                }
            },
        )
        .size_full(),
    )
}
