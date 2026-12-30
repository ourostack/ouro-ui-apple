import Foundation
import os
print("PRINT-LINE")
fflush(stdout)
Logger(subsystem: "bot.ouro.proof", category: "proof").notice("LOG-LINE")
usleep(500_000)
fatalError("CRASH-LINE")
