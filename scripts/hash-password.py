#!/usr/bin/env python3
#
# Print a bcrypt hash for a password.
# Run from a terminal, it asks for the password; when stdin is anything
# else (a pipe, a redirect, CI), it reads from stdin.

import getpass
import bcrypt
import sys

if sys.stdin.isatty():
    password = getpass.getpass("password: ", echo_char="*").encode("utf-8")
else:
    password = sys.stdin.buffer.read().strip()

if not password:
    sys.exit("password is empty")

print(bcrypt.hashpw(password, bcrypt.gensalt()).decode())
