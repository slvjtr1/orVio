import SwiftUI

struct PosterCard: View {
    let title: String
    let subtitle: String?
    let imageURL: String?
    var progress: Double? = nil
    var width: CGFloat = 124
    var height: CGFloat = 186
    var accent: Color = OrVioPalette.highlightCrimson

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottom) {
                OrVioRemoteImage(urlString: imageURL, maxPixelSize: width * 2.5) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(OrVioPalette.surface)
                        .overlay {
                            Image(systemName: "film")
                                .font(.title3)
                                .foregroundStyle(OrVioPalette.secondaryText.opacity(0.4))
                        }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                )

                if let progress, progress > 0.02 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.black.opacity(0.55))
                            Capsule().fill(accent).frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(height: 4)
                    .padding(6)
                }
            }

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(OrVioPalette.primaryText)
                .lineLimit(1)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

struct SkeletonPosterRow: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(OrVioPalette.surface)
                            .frame(width: 124, height: 186)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(OrVioPalette.surface)
                            .frame(width: 96, height: 10)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .redacted(reason: .placeholder)
    }
}
