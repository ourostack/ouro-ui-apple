#if os(iOS)
import OuroHX
import SwiftUI

/// `-titleInPage 1`: a page in a centred column whose own heading is its title (`ouroTitleInPage`), as an app has it on
/// an iPad on its side. Its button hands the title back to the bar, as the app does when the iPad stands up.
/// `-ownHeading 1` draws the heading by hand instead of with `OuroPageHeader`, and `-keepsHeading 1` leaves it in the
/// page beside the bar's title, as an app does at the accessibility text sizes.
struct TitleInPageScene: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "titleInPage") }
    private let ownHeading = UserDefaults.standard.bool(forKey: "ownHeading")
    private let keepsHeading = UserDefaults.standard.bool(forKey: "keepsHeading")
    @State private var titleInPage = true
    @State private var inSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if titleInPage || keepsHeading {
                        if ownHeading {
                            Text("Recipes").font(.largeTitle.bold()).ouroPageTitle()
                        } else {
                            OuroPageHeader("Recipes", size: .lg)
                        }
                    }
                    NavigationLink("Lemon orzo") { Text("Bright, quick and made in one pot.").navigationTitle("Lemon orzo") }
                        .accessibilityIdentifier("title.first")
                    Button("About recipes") { inSheet = true }
                    ForEach(2..<41) { Text("Recipe \($0)").frame(minHeight: 44) }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Recipes")
            .navigationBarTitleDisplayMode(titleInPage ? .inline : .large)
            .toolbar { Button(titleInPage ? "Title in bar" : "Title in page") { titleInPage.toggle() } }
            .sheet(isPresented: $inSheet) {
                VStack {
                    OuroPageHeader("About recipes")
                    Button("Done") { inSheet = false }
                }
                .padding()
            }
            .ouroTitleInPage(titleInPage)
        }
    }
}
#endif
