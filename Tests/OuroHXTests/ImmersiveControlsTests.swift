@testable import OuroHX
import SwiftUI
import Testing

/// Controls over immersive content (`.ouroImmersiveControls`) stand in the bands the hardware takes and never on the
/// content's layout. The geometry is the folded iPhone Duo's cover screen as iOS 27.2's simulator reports it (466 by
/// 678 points, a status column of 84 by 82 at the top trailing corner with the camera in it), an iPad's and an iPhone's.
@Suite struct ImmersiveControlsTests {
    typealias Placement = OuroImmersiveControlsPlacement
    let cover = CGSize(width: 466, height: 678)
    let column = CGRect(x: 382, y: 0, width: 84, height: 82)
    let camera = CGRect(x: 399.7, y: 29.3, width: 37, height: 37)

    @Test("an iPad's full-height side strip is its status bar along the top")
    func iPadStatusBar() {
        let wide = CGSize(width: 1376, height: 1032)
        let band = CGRect(x: 0, y: 0, width: 1376, height: 32)
        let left = CGRect(x: 0, y: 0, width: 32, height: 1032)
        let right = CGRect(x: 1344, y: 0, width: 32, height: 1032)
        for strip in [left, right] {
            #expect(OuroOcclusions.corrected([strip], size: wide, iPad: true) == [band])
            #expect(OuroOcclusions.corrected([strip], size: wide, iPad: false) == [strip])
            let placement = Placement.resolve(size: wide, safeArea: EdgeInsets(), occlusions: OuroOcclusions.corrected([strip], size: wide, iPad: true),
                                              topHeight: 44, bottomHeight: 44)
            #expect(placement.top.minY >= band.maxY)
            #expect(placement.top.minX == 16 && placement.top.maxX == wide.width - 16)
        }
        let other = [
            band, CGRect(x: 0, y: 0, width: 61, height: 1032),
            CGRect(x: 0, y: 400, width: 32, height: 120),
            CGRect(x: 100, y: 0, width: 32, height: 1032),
        ]
        #expect(OuroOcclusions.corrected(other, size: wide, iPad: true) == other)
        // Each half of the screen, as iOS 27.2 reports the strip to the half that touches it.
        let half = CGSize(width: 688, height: 1032)
        for strip in [left, CGRect(x: 656, y: 0, width: 32, height: 1032)] {
            #expect(OuroOcclusions.corrected([strip], size: half, iPad: true) == [CGRect(x: 0, y: 0, width: 688, height: 32)])
        }
        // A window 200 points down the screen: the bar is above it, and nothing in it has to move.
        let above = OuroOcclusions.corrected([CGRect(x: 0, y: -200, width: 32, height: 1032)], size: CGSize(width: 700, height: 600), iPad: true)
        #expect(above == [CGRect(x: 0, y: -200, width: 700, height: 32)])
        let upright = CGSize(width: 1032, height: 1376)
        let portraitBand = CGRect(x: 0, y: 0, width: 1032, height: 32)
        #expect(OuroOcclusions.corrected([portraitBand], size: upright, iPad: true) == [portraitBand])
        // Upside down, the report is along the foot.
        let foot = CGRect(x: 0, y: 1344, width: 1032, height: 32)
        #expect(OuroOcclusions.corrected([foot], size: upright, iPad: true) == [portraitBand])
        #expect(OuroOcclusions.corrected([foot], size: upright, iPad: false) == [foot])
        // The lower half of that screen: the bar is above it, and its right half is told of a band that starts before it.
        #expect(OuroOcclusions.corrected([CGRect(x: 0, y: 656, width: 1032, height: 32)], size: CGSize(width: 1032, height: 688),
                                         screenTop: -688, iPad: true) == [CGRect(x: 0, y: -688, width: 1032, height: 32)])
        #expect(OuroOcclusions.corrected([CGRect(x: -516, y: 1344, width: 1032, height: 32)], size: CGSize(width: 516, height: 1376), iPad: true)
            == [CGRect(x: -516, y: 0, width: 1032, height: 32)])
    }

    @Test("the top bar stands beside the camera's housing, at the top of the screen")
    func topBarBesideTheHousing() {
        let p = Placement.resolve(size: cover, safeArea: EdgeInsets(), occlusions: [column, camera], topHeight: 44, bottomHeight: 44)
        #expect(p.top == CGRect(x: 16, y: 8, width: 382 - 16 - 16, height: 44))
        #expect(!p.top.intersects(column) && !p.top.intersects(camera))
    }

    @Test("the bottom bar uses the width under the housing")
    func bottomBarUsesTheWidthUnderTheHousing() {
        // Reported as a trailing safe inset too: the housing explains it, and the housing is far above this bar.
        let safe = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 84)
        let p = Placement.resolve(size: cover, safeArea: safe, occlusions: [column, camera], topHeight: 44, bottomHeight: 44)
        #expect(p.bottom == CGRect(x: 16, y: 678 - 8 - 44, width: 466 - 32, height: 44))
        #expect(p.top.maxX <= 382 - 16)
    }

    @Test("bars sit in the safe area's bands: under the status bar, over the home indicator")
    func barsInTheSafeAreaBands() {
        let iPad = Placement.resolve(size: CGSize(width: 1032, height: 1376), safeArea: EdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0),
                                     topHeight: 44, bottomHeight: 50)
        #expect(iPad.top == CGRect(x: 16, y: 24, width: 1000, height: 44))
        #expect(iPad.bottom == CGRect(x: 16, y: 1376 - 13 - 50, width: 1000, height: 50))
    }

    @Test("a side inset with nothing reported in it is kept: an iPhone on its side keeps clear of its island")
    func unexplainedInsetIsKept() {
        let p = Placement.resolve(size: CGSize(width: 874, height: 402), safeArea: EdgeInsets(top: 0, leading: 62, bottom: 21, trailing: 62),
                                  topHeight: 44, bottomHeight: 44)
        #expect(p.top.minX == 62 + 16 && p.top.maxX == 874 - 62 - 16)
        #expect(p.bottom.minX == 62 + 16 && p.bottom.maxX == 874 - 62 - 16)
    }

    @Test("a housing across the middle of the top puts the top bar below it")
    func housingAcrossTheMiddle() {
        let island = CGRect(x: 140, y: 11, width: 126, height: 37)
        let p = Placement.resolve(size: CGSize(width: 402, height: 874), safeArea: EdgeInsets(), occlusions: [island], topHeight: 44, bottomHeight: 44)
        #expect(p.top.minY == island.maxY + 8)
        #expect(p.top.minX == 16 && p.top.width == 402 - 32)
    }

    @Test("a band the safe area already holds (an iPad's status bar) leaves the top bar at the safe area's top")
    func bandInsideTheSafeArea() {
        let status = CGRect(x: 0, y: 0, width: 1032, height: 32)
        let p = Placement.resolve(size: CGSize(width: 1032, height: 1376), safeArea: EdgeInsets(top: 32, leading: 0, bottom: 20, trailing: 0),
                                  occlusions: [status], topHeight: 44, bottomHeight: 44)
        #expect(p.top == CGRect(x: 16, y: 32, width: 1000, height: 44))
        #expect(p.bottom == CGRect(x: 16, y: 1376 - 13 - 44, width: 1000, height: 44))
    }

    @Test("an iPad view the system tells nothing about keeps its top bar below the window's status bar")
    func statusBarNobodyReported() {
        let half = CGSize(width: 688, height: 1032)
        let bar = OuroImmersiveStatusBar(frame: CGRect(x: 0, y: 0, width: 1376, height: 32))
        for x in [CGFloat(0), 688] {
            let regions = bar.added(to: [], safeAreaTop: 0, origin: CGPoint(x: x, y: 0))
            let p = Placement.resolve(size: half, safeArea: EdgeInsets(), occlusions: regions, topHeight: 44, bottomHeight: 44)
            #expect(p.top == CGRect(x: 16, y: 40, width: 656, height: 44))
            // The bottom bar, and a view that starts lower down, gain nothing.
            #expect(p.bottom.maxY == 1032 - 8)
            let lower = bar.added(to: [], safeAreaTop: 0, origin: CGPoint(x: x, y: 516))
            #expect(Placement.resolve(size: half, safeArea: EdgeInsets(), occlusions: lower, topHeight: 44, bottomHeight: 44).top.minY == 8)
        }
    }

    @Test("a status bar both reported and read from the window moves the top bar once")
    func statusBarReportedAndRead() {
        // The half that touches the strip iOS reports down the iPad's side, which `corrected` puts along the top.
        let half = CGSize(width: 688, height: 1032)
        let reported = OuroOcclusions.corrected([CGRect(x: 0, y: 0, width: 32, height: 1032)], size: half, iPad: true)
        let both = OuroImmersiveStatusBar(frame: CGRect(x: 0, y: 0, width: 1376, height: 32)).added(to: reported, safeAreaTop: 0, origin: .zero)
        let once = Placement.resolve(size: half, safeArea: EdgeInsets(), occlusions: reported, topHeight: 44, bottomHeight: 44)
        #expect(once.top.minY == 40)
        #expect(Placement.resolve(size: half, safeArea: EdgeInsets(), occlusions: both, topHeight: 44, bottomHeight: 44) == once)
    }

    @Test("a safe area at the top, a hidden status bar and a report of the whole bar each add nothing")
    func statusBarAddsNothing() {
        let bar = OuroImmersiveStatusBar(frame: CGRect(x: 0, y: 0, width: 1376, height: 32))
        #expect(bar.added(to: [], safeAreaTop: 32, origin: .zero).isEmpty)
        let camera = CGRect(x: 382, y: 0, width: 84, height: 82)
        #expect(OuroImmersiveStatusBar().added(to: [camera], safeAreaTop: 0, origin: .zero) == [camera])
        let whole = CGRect(x: -688, y: 0, width: 1376, height: 32)
        #expect(bar.added(to: [whole], safeAreaTop: 0, origin: CGPoint(x: 688, y: 0)) == [whole])
    }

    @Test("the bottom bar rests on the home indicator, in the band it takes, never above the safe area's whole foot")
    func bottomBarOnTheHomeIndicator() {
        let phone = Placement.resolve(size: CGSize(width: 466, height: 678), safeArea: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0),
                                      topHeight: 44, bottomHeight: 44)
        #expect(phone.bottom == CGRect(x: 16, y: 678 - 13 - 44, width: 466 - 32, height: 44))
        #expect(OuroImmersiveControlsMetrics.homeIndicatorBand == 13)
        // A screen with no home indicator keeps the edge gap.
        let bare = Placement.resolve(size: CGSize(width: 466, height: 678), safeArea: EdgeInsets(), topHeight: 44, bottomHeight: 44)
        #expect(bare.bottom == CGRect(x: 16, y: 678 - 8 - 44, width: 466 - 32, height: 44))
    }

    @Test("bars slide in from their own edges, and crossfade under Reduce Motion")
    func motion() {
        #expect(OuroImmersiveControlsMetrics.appearance(.top, reduceMotion: false) == .move(edge: .top))
        #expect(OuroImmersiveControlsMetrics.appearance(.bottom, reduceMotion: false) == .move(edge: .bottom))
        #expect(OuroImmersiveControlsMetrics.appearance(.top, reduceMotion: true) == .fade)
        #expect(OuroImmersiveControlsMetrics.appearance(.bottom, reduceMotion: true).step(reduceMotion: true)
                == .crossfade(duration: OuroTokens.Duration.base))
    }

    /// The modifier draws the bars in an overlay, which is sized to the content and never changes its layout: the
    /// content measures the same with the bars up and down.
    #if os(macOS)
    @MainActor @Test("showing the bars leaves the content's size and place alone")
    func contentHoldsStill() {
        func measured(_ shown: Bool) -> CGSize {
            let content = Color.clear.frame(width: 300, height: 500)
                .ouroImmersiveControls(isPresented: shown) { Text("Close") } bottom: { Text("Share") }
            let host = NSHostingController(rootView: content)
            return host.sizeThatFits(in: CGSize(width: 1000, height: 1000))
        }
        #expect(measured(false) == CGSize(width: 300, height: 500))
        #expect(measured(true) == measured(false))
    }

    /// The first time the bars show, the bottom bar is placed before it has been measured. Placed by its height then,
    /// a bar taller than the 44 points assumed stood that much too low on its first frame and stepped up once measured:
    /// Gatefold's Contents read at y 1365 and then stood at 1341, and a tap where it had shown fell through to the page
    /// (gatefold#614). Its foot stands on its band from the first frame, whatever its height.
    @MainActor @Test("the bottom bar's foot is in place from its first frame, before it is measured")
    func bottomBarFootFromTheFirstFrame() {
        final class Feet { var seen: [CGFloat] = [] }
        let feet = Feet()
        let content = Color.clear.frame(width: 300, height: 500)
            .ouroImmersiveControls(isPresented: true) { Text("Close") } bottom: {
                Color.clear.frame(height: 68)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { feet.seen.append($0) }
            }
        let host = NSHostingView(rootView: content)
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 500)
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        // No safe area here, so the foot is the edge gap above the bottom: 500 - 8.
        #expect(!feet.seen.isEmpty)
        #expect(feet.seen.allSatisfy { $0 == 500 - OuroImmersiveControlsMetrics.edgeGap }, "the foot stood at \(feet.seen)")
    }
    #endif
}
