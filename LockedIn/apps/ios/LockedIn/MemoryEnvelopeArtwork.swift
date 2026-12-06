import LockedInKit
import SwiftUI
import UIKit

/// Paper tones are the same as the web's Keepsake envelope palette.
struct MemoryEnvelopePalette {
    let paper: Color
    let fold: Color
    let flap: Color
    let seal: Color
    let lettering: Color

    init(_ tone: MemoryEnvelopeTone) {
        let colors: (Int, Int, Int, Int, Int)
        switch tone {
        case .clay: colors = (0xe0ad99, 0xbb816c, 0xedbeaa, 0x9d4e37, 0x602d23)
        case .olive: colors = (0xc5ccac, 0x98a478, 0xd9dfc6, 0x62704a, 0x303b22)
        case .linen: colors = (0xe7d5b9, 0xc6aa83, 0xf4e4cc, 0x927047, 0x513b23)
        case .slate: colors = (0xb9cad5, 0x8ba6b7, 0xccdae2, 0x516f81, 0x263f4a)
        }
        paper = Self.ink(colors.0)
        fold = Self.ink(colors.1)
        flap = Self.ink(colors.2)
        seal = Self.ink(colors.3)
        lettering = Self.ink(colors.4)
    }

    private static func ink(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255,
              green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct MemoryEnvelopeArtwork: View {
    enum Face {
        case sealed, open, tucking(MemoryEnvelopeTuckPose)

        var isOpen: Bool { if case .sealed = self { false } else { true } }
        var pose: MemoryEnvelopeTuckPose? { if case .tucking(let pose) = self { pose } else { nil } }
    }

    let access: MemoryAccess
    let envelope: MemoryEnvelope
    let photos: [TogetherMemory]
    let face: Face
    var movingPhotoID: UUID? = nil

    private var palette: MemoryEnvelopePalette { .init(envelope.tone) }
    private var cover: TogetherMemory? {
        let chosen = movingPhotoID ?? envelope.coverPhotoID
        return photos.first { $0.id == chosen } ?? photos.first
    }

    var body: some View {
        Color.clear.aspectRatio(1.68, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    paperLayers(in: geometry.size)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    private func paperLayers(in size: CGSize) -> some View {
        let w = size.width, h = size.height
        let pose = face.pose
        return ZStack {
            if face.isOpen {
                PaperFold.Upward()
                    .fill(LinearGradient(colors: [palette.flap, palette.fold], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: w * 0.92, height: h * 0.41)
                    .position(x: w * 0.5, y: h * 0.245)
            }
            RoundedRectangle(cornerRadius: w * 0.029)
                .fill(palette.fold)
                .frame(width: w * 0.92, height: h * 0.60)
                .shadow(color: .black.opacity(0.19), radius: 4, y: 4)
                .position(x: w * 0.5, y: h * 0.65)
            if photos.count > 1 {
                printFrame(in: size, photo: nil)
                    .rotationEffect(.degrees(12))
                    .position(x: w * 0.60, y: h * (face.isOpen ? 0.435 : 0.353))
            }
            if let cover {
                printFrame(in: size, photo: cover)
                    .rotationEffect(.degrees(pose?.printAngle ?? (face.isOpen ? -7 : -9)))
                    .position(x: w * (pose?.printX ?? 0.48),
                              y: h * (pose?.printY ?? (face.isOpen ? 0.47 : 0.344)))
            }
            pocket(in: size)
            if !face.isOpen {
                PaperFold.Downward()
                    .fill(LinearGradient(colors: [palette.flap, palette.paper], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: palette.lettering.opacity(0.22), radius: 1, y: 1)
                    .frame(width: w * 0.92, height: h * 0.35)
                    .position(x: w * 0.5, y: h * 0.527)
                Image(systemName: "sparkle")
                    .font(.system(size: w * 0.062, weight: .semibold))
                    .foregroundStyle(Color(red: 1, green: 0.965, blue: 0.92))
                    .frame(width: w * 0.124, height: w * 0.124)
                    .background(palette.seal, in: .circle)
                    .overlay { Circle().strokeBorder(.white.opacity(0.27), lineWidth: 1.6) }
                    .shadow(color: .black.opacity(0.21), radius: 2, y: 2)
                    .position(x: w * 0.5, y: h * 0.654)
            }
            Text("for us")
                .font(.system(size: w * 0.058, design: .serif).italic())
                .foregroundStyle(palette.lettering)
                .position(x: w * 0.81, y: h * 0.831)
            if let pose, pose.handOpacity > 0 {
                let width = w * 0.38
                let height = h * 0.45
                TuckingHand()
                    .fill(Color(red: 0.98, green: 0.88, blue: 0.79))
                    .overlay { TuckingHand().stroke(palette.lettering, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)) }
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 2)
                    .frame(width: width, height: height)
                    .position(x: w * pose.handX + width * 0.41, y: h * pose.handY - height * 0.11)
                    .opacity(pose.handOpacity)
            }
        }
        .frame(width: w, height: h)
    }

    private func printFrame(in size: CGSize, photo: TogetherMemory?) -> some View {
        let width = size.width * 0.40, height = size.height * 0.53
        return VStack(spacing: 0) {
            if let photo, let shelf = access.shelf {
                MemoryPicture(shelf: shelf, relationshipID: access.relationshipID, accessID: access.id,
                              photoID: photo.id, size: .thumbnail, paperPrint: true)
                    .id(photo.id)
            } else {
                Rectangle().fill(palette.flap.opacity(0.55))
            }
        }
        .frame(width: width, height: height * 0.79)
        .clipped()
        .padding(width * 0.048)
        .padding(.bottom, height * 0.13)
        .background(Color(red: 1, green: 0.986, blue: 0.947))
        .shadow(color: .black.opacity(0.17), radius: 2, y: 2)
    }

    private func pocket(in size: CGSize) -> some View {
        ZStack {
            LinearGradient(colors: [palette.paper, palette.fold], startPoint: .topLeading, endPoint: .bottomTrailing)
            PaperFold.Sides().fill(palette.fold.opacity(0.46))
            PaperFold.Upward().fill(palette.paper)
                .scaleEffect(x: 1, y: 0.48, anchor: .bottom)
        }
        .clipShape(.rect(cornerRadius: size.width * 0.023))
        .frame(width: size.width * 0.92, height: size.height * 0.60)
        .position(x: size.width * 0.50, y: size.height * 0.65)
    }
}

private enum PaperFold {
    struct Upward: Shape {
        func path(in rect: CGRect) -> Path {
            polygon(rect, [(0, 1), (0.5, 0), (1, 1)])
        }
    }

    struct Downward: Shape {
        func path(in rect: CGRect) -> Path {
            polygon(rect, [(0, 0), (1, 0), (0.516, 1), (0.484, 1)])
        }
    }

    struct Sides: Shape {
        func path(in rect: CGRect) -> Path {
            polygon(rect, [(0, 0), (0.5, 0.55), (1, 0), (1, 1), (0, 1)])
        }
    }

    private static func polygon(_ rect: CGRect, _ points: [(CGFloat, CGFloat)]) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: rect.minX + rect.width * $0.0, y: rect.minY + rect.height * $0.1) })
            path.closeSubpath()
        }
    }
}

/// A stationery-style silhouette, drawn as vector geometry so it stays crisp
/// from the compact confirmation to larger displays.
private struct TuckingHand: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: rect.width * x, y: rect.height * y) }
        return Path { pen in
            pen.move(to: point(0.99, 0.04))
            pen.addLine(to: point(0.74, 0.06))
            pen.addQuadCurve(to: point(0.51, 0.24), control: point(0.64, 0.08))
            pen.addQuadCurve(to: point(0.40, 0.41), control: point(0.47, 0.30))
            pen.addLine(to: point(0.11, 0.49))
            pen.addCurve(to: point(0.13, 0.66), control1: point(-0.025, 0.54), control2: point(0.02, 0.69))
            pen.addLine(to: point(0.39, 0.63))
            pen.addLine(to: point(0.27, 0.77))
            pen.addCurve(to: point(0.37, 0.88), control1: point(0.17, 0.88), control2: point(0.27, 0.99))
            pen.addLine(to: point(0.57, 0.72))
            pen.addQuadCurve(to: point(0.74, 0.58), control: point(0.68, 0.66))
            pen.addLine(to: point(0.99, 0.55))
            pen.closeSubpath()
        }
    }
}

@MainActor @Observable final class MemoryTuckFeedback {
    struct Event: Identifiable {
        let id = UUID()
        let access: MemoryAccess
        let tuck: MemoryEnvelopeTuck
        let onEnvelope: Bool
    }

    private(set) var event: Event?

    func show(photoIDs: [UUID], in envelopeID: UUID, access: MemoryAccess, onEnvelope: Bool = false) {
        guard let shelf = access.shelf, let photos = shelf.photos,
              shelf.envelopes?.contains(where: { $0.id == envelopeID }) == true,
              let tuck = MemoryEnvelopeTuck(envelopeID: envelopeID, photoIDs: photoIDs, gallery: photos) else { return }
        event = .init(access: access, tuck: tuck, onEnvelope: onEnvelope)
    }

    func clear(_ id: UUID? = nil) {
        if id == nil || event?.id == id { event = nil }
    }
}

struct MemoryTuckArtwork: View {
    let event: MemoryTuckFeedback.Event
    let envelope: MemoryEnvelope
    let photos: [TogetherMemory]

    @State private var began = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            let progress = context.date.timeIntervalSince(began) / MemoryEnvelopeTuckPose.duration
            if progress < 1 {
                MemoryEnvelopeArtwork(access: event.access, envelope: envelope, photos: photos,
                                      face: .tucking(.init(progress: progress)), movingPhotoID: event.tuck.photoIDs.first)
            } else {
                MemoryEnvelopeArtwork(access: event.access, envelope: envelope, photos: photos, face: .open)
            }
        }
        .accessibilityHidden(true)
    }
}

struct MemoryTuckToast: View {
    let event: MemoryTuckFeedback.Event
    let envelope: MemoryEnvelope
    let photos: [TogetherMemory]
    let onEnd: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var summary: String {
        let count = event.tuck.photoIDs.count
        return count == 1 ? "Photo tucked in" : "\(count) photos tucked in"
    }

    var body: some View {
        VStack(spacing: 5) {
            if !reduceMotion, !event.onEnvelope {
                MemoryTuckArtwork(event: event, envelope: envelope, photos: photos)
                    .aspectRatio(1.68, contentMode: .fit)
                    .frame(maxWidth: 146)
                    .clipped()
            }
            Label(summary, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LockedInTheme.ink)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(LockedInTheme.paper, in: .rect(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(LockedInTheme.rule) }
        .shadow(color: .black.opacity(0.17), radius: 13, y: 4)
        .task {
            UIAccessibility.post(notification: .announcement, argument: summary)
            do { try await Task.sleep(for: .seconds(2.25)) }
            catch { return }
            onEnd()
        }
        .allowsHitTesting(false)
    }
}
