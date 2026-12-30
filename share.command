#!/bin/bash
# Double-click to make a zip of DeskGroups for other people, in the build folder. Installs nothing.
exec "$(dirname "$0")/build.command" --share
