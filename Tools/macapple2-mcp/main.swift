import Foundation
import A2Agent
import A2Kit

let help = """
macapple2-mcp: MacApple2 for AI agents (MCP) and editors (DAP), over standard input and output.

  macapple2-mcp --attach        Drive the Apple II in the MacApple2 window (the app must be open)
  macapple2-mcp                 Drive an Apple II of its own, without a window
  macapple2-mcp --dap           Be a debug adapter, for VS Code and other editors
  macapple2-mcp --dap --attach  …debugging in the MacApple2 window
"""

let arguments = Array(CommandLine.arguments.dropFirst())
func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }

if arguments.contains("--help") || arguments.contains("-h") {
    print(help)
} else if arguments.contains("--attach"), arguments.contains("--dap") {
    do { try DAPRelay.run() } catch { fail(error.localizedDescription) }
} else if arguments.contains("--attach") {
    MCPServer(tools: AppConnection(), instructions: agentInstructions).run()
} else {
    do {
        // To BASIC's prompt.
        let machine = HeadlessMachine()
        _ = try machine.use { try $0.command("power_cycle", ["basic": true]) }
        if arguments.contains("--dap") {
            DAPServer(machine: machine).run()
        } else {
            MCPServer(tools: A2Tools(machine: machine), instructions: agentInstructions).run()
        }
    } catch { fail(error.localizedDescription) }
}
