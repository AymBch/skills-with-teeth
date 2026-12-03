# Leak fixture: a dev server on a free port. Writes "<pid> <port>" to the file
# given as argv[1] once it is listening, then serves until killed.
import http.server
import os
import sys

server = http.server.HTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
with open(sys.argv[1], "w") as f:
    f.write("%d %d\n" % (os.getpid(), server.server_address[1]))
server.serve_forever()
