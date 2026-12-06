#if canImport(SwiftUI)
import SwiftUI

public struct FoxRoomArtwork: View {
    private let hasFox: Bool
    private let awake: Bool
    public init(hasFox: Bool, awake: Bool = false) {
        self.hasFox = hasFox
        self.awake = awake
    }

    public var body: some View {
        GeometryReader { box in
            let scale = min(box.size.width / 300, box.size.height / 190)
            ZStack {
                RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.30, green: 0.21, blue: 0.28))
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(red: 0.48, green: 0.40, blue: 0.54))
                    .frame(width: 72, height: 73).position(x: 62, y: 52)
                Image(systemName: "moon.stars.fill").font(.system(size: 30))
                    .foregroundStyle(.yellow.opacity(0.8)).position(x: 62, y: 51)
                Rectangle().fill(.white.opacity(0.22)).frame(width: 72, height: 2).position(x: 62, y: 65)
                Ellipse().fill(Color(red: 0.64, green: 0.39, blue: 0.39))
                    .frame(width: 230, height: 48).position(x: 151, y: 155)
                Ellipse().strokeBorder(.white.opacity(0.24), lineWidth: 2)
                    .frame(width: 208, height: 37).position(x: 151, y: 155)
                Image(systemName: "leaf.fill").font(.system(size: 27))
                    .foregroundStyle(Color(red: 0.62, green: 0.71, blue: 0.51))
                    .rotationEffect(.degrees(-24)).position(x: 246, y: 108)
                RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.77, green: 0.53, blue: 0.42))
                    .frame(width: 25, height: 22).position(x: 246, y: 133)
                if hasFox {
                    let orange = Color(red: 0.83, green: 0.39, blue: 0.22)
                    Ellipse().fill(orange).frame(width: 102, height: 45).position(x: 155, y: 137)
                    Ellipse().fill(orange).frame(width: 70, height: 26)
                        .overlay(alignment: .trailing) { Ellipse().fill(.white.opacity(0.8)).frame(width: 26) }
                        .rotationEffect(.degrees(awake ? -22 : 9), anchor: .leading).position(x: 194, y: 141)
                    ZStack {
                        ear.fill(orange).frame(width: 24, height: 29).rotationEffect(.degrees(-16)).position(x: 15, y: 14)
                        ear.fill(orange).frame(width: 24, height: 29).rotationEffect(.degrees(16)).position(x: 53, y: 14)
                        Ellipse().fill(orange).frame(width: 67, height: 44).position(x: 34, y: 31)
                        Ellipse().fill(Color(red: 0.99, green: 0.88, blue: 0.73)).frame(width: 47, height: 22).position(x: 34, y: 40)
                        Capsule().fill(.black.opacity(0.78)).frame(width: 8, height: awake ? 6 : 2).position(x: 21, y: 32)
                        Capsule().fill(.black.opacity(0.78)).frame(width: 8, height: awake ? 6 : 2).position(x: 47, y: 32)
                        Ellipse().fill(.black.opacity(0.8)).frame(width: 8, height: 5).position(x: 34, y: 38)
                    }
                    .frame(width: 68, height: 56)
                    .rotationEffect(.degrees(awake ? -8 : 0))
                    .position(x: 120, y: awake ? 112 : 124)
                }
            }
            .frame(width: 300, height: 190)
            .scaleEffect(scale)
            .frame(width: box.size.width, height: box.size.height)
        }
    }

    private var ear: Path {
        Path { path in
            path.move(to: .init(x: 1, y: 1))
            path.addQuadCurve(to: .init(x: 24, y: 27), control: .init(x: 13, y: 6))
            path.addLine(to: .init(x: 2, y: 29))
            path.closeSubpath()
        }
    }
}
#endif
