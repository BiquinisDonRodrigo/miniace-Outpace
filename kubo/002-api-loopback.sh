#!/bin/sh
# Bind the Kubo HTTP API (RPC) to loopback only. Only the gateway needs to
# be reachable from the Docker network (the acestream container resolves
# IPFS/IPNS playlists through it); the API allows full control of the node
# without authentication, so it must stay inside the container.
ipfs config Addresses.API /ip4/127.0.0.1/tcp/5001
