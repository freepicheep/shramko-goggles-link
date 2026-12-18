import CoreGraphics
import GogglesEngine

// A command-line tool has no connection to the window server until it asks for one. Capturing a single window
// needs it and aborts without (CGS_REQUIRE_INIT).
_ = CGMainDisplayID()
Engine.main()
