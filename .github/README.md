> **This is a modified copy of [instructure/canvas-ios](https://github.com/instructure/canvas-ios).**
> It is not made, supported or endorsed by Instructure. It was copied on 24 December 2026 from upstream
> commit `195fb97b2`, and the commit history here shows every change after that. The licence is still the
> [AGPLv3](./LICENSE), and all upstream copyright notices apply.

# Canvas iOS Apps

This copy builds one app, from the `Student` project. After the login, the person's role decides the view: student, teacher or
parent. The teacher's and the parent's screens come from the projects `Teacher` and `Parent`, as the frameworks `TeacherKit` and
`ParentKit`. `Core` holds the shared code. The folder `Horizon` is upstream's career product and is not in our app.

## Getting Started on Development

1. Clone the repository

```sh
git clone "<the address of this repository>" learning-app-ios
```

2. Install Homebrew

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

3. CD to the project root folder to install project dependencies defined in the `Brewfile`

```sh
make provision
```

4. CD to the project root folder to generate project files and build yarn dependencies
```sh
make sync
```

### Troubleshooting

#### make sync error
If you run into the error *xcrun: error: SDK "iphoneos" cannot be located`.*

Set Xcode Command Line Tools: 
```sh
 sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
```

#### NPM error
If you have an NPM related error try installing watchman directly. 
```sh
brew install watchman
```

and then run 
```sh
sudo launchctl limit maxfiles 16384 16384 && ulimit -n 16384
```

### Secrets

Any static keys, tokens, passwords, or other secrets that need to be available in the app bundle should be added as a case to `Secret.swift`.

The secrets necessary for a particular build are generated as data assets using a script.

```sh
yarn build-secrets "testSecret=value1" "k5SubAccountId=value2"
```

## Contributing Guiding Principles

### Simple

Writing an app is complex. Decisions made from the beginning have a big impact on the end result.

We strive to maintain a simple architecture that is easy to understand and pick up. Someone familiar with the platform should be productive within a single day.

Code should be self-documenting and easy to follow.

```
Ugly code is easy to recognize and its cost is easy to estimate. Neither is true for a wrong abstraction.
- Dan Abramov
```

### Easy to Debug

Surprise! Apps have bugs. Industry average is 15-50 defects per 1000 lines of code.

We build our apps in a way that makes finding and fixing issues is as easy as possible.

### Testable

Writing code in a testable way is paramount for long term success. These apps are built in a way that makes our unit testing surface as large as possible.

### Conventions

We make and keep strong [conventions](./guidelines/CONVENTIONS.md) in order to reduce mental overhead.

We adhere to our [Swift Style Guide](./guidelines/swift-style-guide.md).

### No Tricky Stuff

We do things the Apple prescribed way because it offers the best long term predictability with minimal maintenance.

### Fat Model, Thin Controller

Models & Presenters handle as much of the business logic as possible. This allows a wide unit testing surface. Views & View Controllers should be as small as possible.

### Predictable

By scrutinizing each dependency we bring in, the code we write is our responsibility. Unit tests are a key portion of the code we write, so as time passes, the code that worked 2 years ago still works today.

### Automation

We don't do any manual QA of our products. We write code that tests our apps for us.

### Prune Legacy Code

😬 One day React Native, Cocoapods, and other old frameworks will be fully replaced by the swift architecture in Core. Eventually. Hopefully. 🤞


## Using the Canvas Apps

### How to connect to a Canvas server

The app logs in to one school only. A signed build has the address and the key of that server in its `Info.plist`, see
`Core/Core/Features/Login/SchoolLogin.swift`. The public code has none, so a build from it shows only the start page.

A debug build takes other values from its launch arguments. In Xcode: `Scheme` > `Edit Scheme` > `Run` > `Arguments`.

```
-SchoolLogin '<dict><key>host</key><string>HOST</string><key>clientID</key><string>ID</string><key>clientSecret</key><string>KEY</string></dict>'
```

Do not save these values in a shared scheme, because this repository is public.

### Generating icons from [instructure.design](https://instructure.design/#iconography)

Most, if not all of the icons used in the Canvas apps can be found in instructure-icons, but are defined as React components, SVG, & Sketch files. Since iOS does not handle SVG files in UIImageViews natively, these are converted to PDF.

```sh
yarn build-icons
```

### Running the unit tests

The schemes `Core`, `Student`, `Teacher` and `Parent` hold the tests. In Xcode, choose one and press Command-U.

On GitHub, start the workflow `Unit tests` by hand. It takes the part to test and, if you want, the names of test classes:

```sh
gh workflow run unit-tests.yml --ref next -f app=Parent -f only="ParentExperienceTests"
```

After a red run of a whole part, its red classes run once more, alone. A test that is green then stands in the log as "RED UNDER LOAD, GREEN ALONE".

Without a Mac, `.github/workflows/scan.yml` shows how to check the style and the syntax of the Swift files on Linux.

## Open Source Licenses Used

We have a script that should ensure the correct license header comments are in place:

```sh
yarn update-headers
```

#### Our applications are licensed under the AGPLv3 License.

```
This file is part of Canvas.
Copyright (C) 2019-present  Instructure, Inc.

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as
published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program.  If not, see <https://www.gnu.org/licenses/>.
```

## Xcode Templates

Xcode templates can be found under the `./.github/templates` directory. Copy the contents of that directory to `~/Library/Developer/Xcode/Templates/`. Run `make sync` to update your project after you have created your files from these templates.
