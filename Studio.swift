import CoreText
import SwiftUI

extension Color {
  init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  static let graphite = Color(rgb: 0x101114), panel = Color(rgb: 0x1B1D22),
    raised = Color(rgb: 0x252830), lime = Color(rgb: 0xC4F36B), muted = Color(rgb: 0xA3A6AD),
    paper = Color(rgb: 0xF6F5F1), gold = Color(rgb: 0xF4BE69)
}
extension Font {
  private static let faces: [String] = ["Manrope_500Medium", "Manrope_800ExtraBold"].map { name in
    guard let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"),
      let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider),
      let face = font.postScriptName
    else { return "HelveticaNeue-Bold" }
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    return face as String
  }
  static func studio(_ size: CGFloat, _ heavy: Bool = true) -> Font {
    .custom(faces[heavy ? 1 : 0], size: size, relativeTo: size >= 25 ? .title : .body)
  }
}
struct Tactile: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduce
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.contentShape(Rectangle()).scaleEffect(
      configuration.isPressed && !reduce ? 0.965 : 1
    ).opacity(configuration.isPressed ? 0.8 : 1).animation(
      .snappy(duration: 0.2), value: configuration.isPressed)
  }
}
extension View {
  func card(_ color: Color = .panel) -> some View {
    padding(17).frame(maxWidth: .infinity, alignment: .leading).background(
      color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
  func eyebrow() -> some View {
    font(.studio(11)).tracking(1.25).textCase(.uppercase).foregroundStyle(Color.muted)
  }
}
struct Frames: View {
  var live: Bool
  @Environment(\.accessibilityReduceMotion) var reduce
  @State var up = false
  var body: some View {
    ZStack {
      Ellipse().fill(.black.opacity(0.24)).frame(width: 200, height: 10).blur(radius: 7).offset(
        y: 50)
      Canvas { g, z in
        g.scaleBy(x: z.width / 320, y: z.height / 140)
        func line(_ pts: [CGPoint], _ color: Color, _ width: CGFloat) {
          var p = Path()
          p.addLines(pts)
          g.stroke(
            p, with: .color(color),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
          g.fill(
            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
            with: .color(color))
        }
        for mirror in [false, true] {
          g.drawLayer { layer in
            if mirror {
              layer.translateBy(x: 320, y: 0)
              layer.scaleBy(x: -1, y: 1)
            }
            var arm = Path()
            arm.move(to: CGPoint(x: 12, y: 48))
            arm.addCurve(
              to: CGPoint(x: 123, y: 9), control1: CGPoint(x: 37, y: 36),
              control2: CGPoint(x: 99, y: 8))
            arm.addQuadCurve(to: CGPoint(x: 148, y: 30), control: CGPoint(x: 138, y: 8))
            layer.stroke(
              arm, with: .color(Color(rgb: 0x191B1B)),
              style: StrokeStyle(lineWidth: 10, lineCap: .round))
            layer.stroke(arm, with: .color(.white.opacity(0.18)), lineWidth: 1)
            var p = Path()
            p.move(to: .init(x: 6, y: 38))
            p.addQuadCurve(to: .init(x: 150, y: 42), control: .init(x: 80, y: 24))
            p.addCurve(
              to: .init(x: 104, y: 124), control1: .init(x: 145, y: 92),
              control2: .init(x: 139, y: 120))
            p.addCurve(
              to: .init(x: 14, y: 66), control1: .init(x: 29, y: 130),
              control2: .init(x: 27, y: 117))
            p.addLine(to: .init(x: 6, y: 60))
            p.closeSubpath()
            layer.fill(
              p,
              with: .linearGradient(
                Gradient(colors: [Color(rgb: 0x55585A), .black, Color(rgb: 0x232529)]),
                startPoint: .init(x: 70, y: 30), endPoint: .init(x: 70, y: 115)))
            layer.stroke(p, with: .color(.black), lineWidth: 2)
            var lens = Path()
            lens.move(to: .init(x: 30, y: 52))
            lens.addCurve(
              to: .init(x: 134, y: 56), control1: .init(x: 36, y: 41),
              control2: .init(x: 116, y: 40))
            lens.addCurve(
              to: .init(x: 101, y: 114), control1: .init(x: 138, y: 73),
              control2: .init(x: 126, y: 111))
            lens.addCurve(
              to: .init(x: 30, y: 52), control1: .init(x: 39, y: 122),
              control2: .init(x: 31, y: 103))
            layer.fill(
              lens,
              with: .linearGradient(
                Gradient(colors: [
                  Color(rgb: 0x11141B), Color(rgb: 0x414951), Color(rgb: 0x20272E),
                  Color(rgb: 0x080A0C),
                ]), startPoint: .init(x: 20, y: 26), endPoint: .init(x: 120, y: 105)))
            layer.stroke(lens, with: .color(.black), lineWidth: 2)
            layer.clip(to: lens)
            for x in [55, 71] {
              var stripe = Path()
              stripe.move(to: .init(x: x + 32, y: 34))
              stripe.addLine(to: .init(x: x - 36, y: 122))
              layer.stroke(stripe, with: .color(.white.opacity(0.065)), lineWidth: x == 55 ? 14 : 5)
            }
          }
        }
        line([.init(x: 145, y: 49), .init(x: 160, y: 46), .init(x: 175, y: 49)], .black, 16)
        line(
          [.init(x: 140, y: 42), .init(x: 160, y: 40), .init(x: 180, y: 42)], Color(rgb: 0x44474B),
          2)
        for x: CGFloat in [18, 302] {
          dot(x, 49, 8, .black)
          dot(x, 49, 6, Color(rgb: 0x494D53))
          dot(x, 49, 5, .black)
          dot(x, 49, 3, x == 18 ? .indigo : (live ? .red : .lime))
          dot(x - 1, 48, 1, .white)
        }
      }.aspectRatio(320 / 140, contentMode: .fit).rotationEffect(.degrees(-5)).offset(
        y: up ? -4 : 2)
    }.onAppear {
      if !reduce { withAnimation(.easeInOut(duration: 2.3).repeatForever()) { up = true } }
    }.accessibilityHidden(true)
  }
}
