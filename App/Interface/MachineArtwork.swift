import AppCore
import SwiftUI

/// The same landscape identifies a machine in the sidebar and its detail view.
/// It is artwork, never a recording or a screenshot of the guest.
struct MachineArtwork: View {
    let theme: Landscape
    var thumbnail = false

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 300, y: size.height / 218)
            drawDisplay(in: &context)
        }
        .aspectRatio(300 / 218, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func drawDisplay(in context: inout GraphicsContext) {
        let metal = ["949598", "E8EAEE", "FCFCFB", "D5D7DC", "AAABB1"].map(Color.init(hex:))
        let pedestal = CGRect(x: 108, y: 211, width: 84, height: 3)
        context.fill(
            Path(ellipseIn: CGRect(x: 75, y: 207, width: 150, height: 11)),
            with: .radialGradient(Gradient(colors: [.black.opacity(0.38), .clear]),
                                  center: CGPoint(x: 150, y: 212), startRadius: 0, endRadius: 68)
        )
        var stand = Path()
        stand.move(to: CGPoint(x: 119, y: 171))
        stand.addLine(to: CGPoint(x: 181, y: 171))
        stand.addCurve(to: CGPoint(x: 192, y: 211), control1: CGPoint(x: 183, y: 208), control2: CGPoint(x: 182, y: 203))
        stand.addLine(to: CGPoint(x: 108, y: 211))
        stand.addCurve(to: CGPoint(x: 119, y: 171), control1: CGPoint(x: 118, y: 203), control2: CGPoint(x: 117, y: 208))
        context.fill(stand, with: .linearGradient(
            Gradient(colors: ["6D6E72", "8E9095", "B9BCC0", "DEDFE2", "F4F4F6", "A6A8AD", "ECEDEF"].map(Color.init(hex:))),
            startPoint: CGPoint(x: 0, y: 184), endPoint: CGPoint(x: 0, y: 212)
        ))
        context.fill(Path(roundedRect: pedestal, cornerRadius: 1),
                     with: .linearGradient(Gradient(colors: metal), startPoint: CGPoint(x: 108, y: 0), endPoint: CGPoint(x: 192, y: 0)))
        let caseRect = CGRect(x: 1, y: 1, width: 298, height: 185)
        let body = Path(roundedRect: caseRect, cornerRadius: thumbnail ? 23 : 11)
        context.fill(body, with: .linearGradient(Gradient(colors: metal), startPoint: .zero,
                                                 endPoint: CGPoint(x: 300, y: 185)))
        let bezel = Path(roundedRect: caseRect.insetBy(dx: 1.3, dy: 1.3), cornerRadius: thumbnail ? 21 : 10)
        context.fill(bezel, with: .color(Color(hex: "101013")))
        let inset = thumbnail ? 11.0 : 8.0
        let bounds = caseRect.insetBy(dx: inset, dy: inset)
        let screen = Path(roundedRect: bounds, cornerRadius: thumbnail ? 12 : 4)
        var canvas = context
        canvas.clip(to: screen)
        canvas.translateBy(x: bounds.minX, y: bounds.minY)
        canvas.scaleBy(x: bounds.width / 300, y: bounds.height / 180)
        theme.draw(in: &canvas, simplified: thumbnail)
        if !thumbnail {
            context.fill(Path(ellipseIn: CGRect(x: 149, y: 4, width: 2, height: 2)), with: .color(Color(hex: "283043")))
        }
    }
}

enum Landscape: Int, CaseIterable {
    case coast, desert, alpine, twilight

    init(_ machine: Machine) {
        let seed = machine.name.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        switch machine.hardware?.system {
        case "Linux": self = seed.isMultiple(of: 2) ? .desert : .twilight
        default: self = seed.isMultiple(of: 2) ? .alpine : .coast
        }
    }

    private var palette: [String] {
        switch self {
        case .coast:
            ["456BE6", "8FCDF9", "FEDDC7", "FFF9D7", "A399E4", "726BC2", "4247AD", "1A2372", "131641"]
        case .desert:
            ["6E3EAA", "FA8082", "FFDC91", "FFF6C7", "F59A68", "E66356", "B6325F", "642263", "311945"]
        case .alpine:
            ["0058A7", "3ABAD2", "F4F3D1", "FFFFDC", "68BAC5", "168DA1", "0A5D78", "063856", "031F36"]
        case .twilight:
            ["211159", "7945D8", "FF9EAF", "FFF1D6", "BE6CD6", "7945B6", "4B3186", "281567", "170E37"]
        }
    }

    func draw(in context: inout GraphicsContext, simplified: Bool) {
        let p = palette.map(Color.init(hex:))
        let sun = CGPoint(x: 195, y: 68)
        context.fill(Path(CGRect(x: 0, y: 0, width: 300, height: 180)), with: .linearGradient(
            Gradient(colors: [p[0], p[1], p[2]]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 110)
        ))
        context.fill(Path(CGRect(x: 0, y: 0, width: 300, height: 140)), with: .radialGradient(
            Gradient(colors: [p[3].opacity(0.65), p[2].opacity(0)]), center: sun, startRadius: 0, endRadius: 80
        ))
        context.fill(Path(ellipseIn: CGRect(x: 174, y: 47, width: 42, height: 42)), with: .color(p[3]))
        if !simplified {
            for i in 1...34 {
                let x = CGFloat((i * 67) % 300)
                let y = CGFloat((i * 83) % 47)
                let size = i.isMultiple(of: 5) ? 1.4 : 0.75
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: size, height: size)),
                             with: .color(.white.opacity(self == .twilight ? 0.85 : 0.42)))
            }
        }
        func ridge(_ points: [(CGFloat, CGFloat)], _ index: Int, bottom: CGFloat) {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: bottom))
            for (x, y) in points { path.addLine(to: CGPoint(x: x, y: y)) }
            path.addLine(to: CGPoint(x: 300, y: bottom))
            path.closeSubpath()
            context.fill(path, with: .linearGradient(
                Gradient(colors: [p[index], p[index].mix(with: p[2], by: 0.26)]),
                startPoint: CGPoint(x: 0, y: 50), endPoint: CGPoint(x: 0, y: bottom)
            ))
        }
        ridge([(0, 76), (65, 77), (92, 69), (123, 81), (139, 77), (151, 81), (158, 80),
               (184, 88), (210, 72), (216, 73), (247, 57), (300, 77)], 4, bottom: 112)
        ridge([(0, 70), (37, 84), (53, 79), (78, 81), (115, 89), (142, 88), (169, 97),
               (178, 95), (203, 91), (237, 75), (255, 78), (300, 57)], 5, bottom: 112)
        ridge([(0, 49), (19, 56), (53, 72), (68, 73), (87, 84), (109, 86), (132, 99),
               (156, 107), (198, 104), (227, 96), (245, 90), (267, 88), (300, 76)], 6, bottom: 112)
        let water = Path(CGRect(x: 0, y: 111, width: 300, height: 70))
        context.fill(water, with: .linearGradient(
            Gradient(colors: [p[1], p[6]]), startPoint: CGPoint(x: 0, y: 110), endPoint: CGPoint(x: 0, y: 171)
        ))
        context.fill(water, with: .radialGradient(
            Gradient(colors: [p[3].opacity(0.94), p[2].opacity(0)]),
            center: CGPoint(x: sun.x, y: 90), startRadius: 22, endRadius: 91
        ))
        if !simplified {
            for i in 1...40 {
                let width = CGFloat(2 + (i * 17) % 20)
                let x = sun.x - width / 2 + CGFloat((i * 19) % 29) - 15
                context.fill(Path(CGRect(x: x, y: 111 + CGFloat(i) * 1.45, width: width, height: 0.7)),
                             with: .color(p[3].opacity(0.66)))
            }
        }
        ridge([(0, 142), (130, 132), (174, 136), (218, 127), (254, 120), (268, 105), (300, 96)], 7, bottom: 182)
        ridge([(0, 77), (29, 92), (53, 98), (86, 119), (113, 121), (152, 137), (209, 155),
               (256, 170), (300, 173)], 8, bottom: 182)
    }
}

private extension Color {
    init(hex: String) {
        let rgb = Int(hex, radix: 16) ?? 0
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
