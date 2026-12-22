import SwiftUI

/// SwiftUI's `State` property wrapper. In the macOS 27 SDK, writing `@State` picks a macro that needs full Xcode.
/// This name picks the wrapper, so FixWhy also builds with only the Command Line Tools.
typealias ViewState = SwiftUI.State
