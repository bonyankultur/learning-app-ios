# GitHub Copilot Preferences

## Project Context

- Canvas is a learning management system. This copy builds ONE iOS app from it, for students, teachers and parents
- The Canvas xcworkspace consists of multiple Xcode projects
- Our app is the app of the Student project. The teacher's and the parent's screens come from the frameworks TeacherKit and ParentKit
- All of them share the Core project. The folder Horizon is not in our app
- The rules in CLAUDE.md win over this file
- The apps are written in Swift and use a mix of UIKit and SwiftUI
- The workspace uses SwiftLint for code style and formatting
- The workspace uses XcodeGen for generating the Xcode project files 

## Response Preferences

- Be concise and prioritize code examples
- Suggest Swift solutions with proper typing
- Use Swift, SwiftUI and Combine best practices appropriately
- Reference existing project patterns when suggesting new implementations
- When explaining code, focus on implementation details and potential edge cases

## Tool Usage Preferences

- Prefer searching through codebase before suggesting solutions
- Use error checking after code edits
- When given a ticket identifier, use Atlassian MCP server to gather information about the task
- When given a Figma link, use Figma MCP server to gather design details

## Code Style Preferences
- Follow SwiftLint rules strictly - they are enforced in all Swift files
- The following is critical: Only add explanatory inline code comments if you are specifically asked to, the code should be self-explanatory 

## Implementation Preferences
- Follow project's component structure and naming conventions
- Use existing utility functions and shared components when possible
- Ensure the code compiles and runs without errors
- If you create a new file, ensure you call `make sync` in the terminal so the file is added to the Xcode project
- When writing tests, make sure the tests pass
- When you are asked to write tests, ensure they are written in the same manner as existing tests in the project

## Building and Testing Preferences
- When you invoke xcodebuild to build for test, use the scheme of the part: `Core`, `Student`, `Teacher` or `Parent`
- When you invoke xcodebuild to build for run or test, use the latest iOS Simulator available