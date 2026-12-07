#!/usr/bin/env node
import { connect, createServer, isIP } from "node:net";

const [address, api, actions, lanApi, lanActions] = process.argv.slice(2);
const localPorts = [api, actions].map(Number);
const lanPorts = [lanApi, lanActions].map(Number);
const ports = [...localPorts, ...lanPorts];
const isPrivate = isIP(address) === 4
  && /^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)/.test(address);

if (process.argv.length !== 7 || !isPrivate || new Set(ports).size !== 4
    || !ports.every(port => Number.isInteger(port) && port >= 1024 && port <= 65535)) {
  console.error("Usage: node scripts/forward-convex-lan.mjs <private IPv4> <local API port> <local actions port> <LAN API port> <LAN actions port>");
  process.exit(1);
}

for (const [index, localPort] of localPorts.entries()) {
  const server = createServer(client => {
    const upstream = connect(localPort, "127.0.0.1");
    client.on("error", () => upstream.destroy());
    upstream.on("error", () => client.destroy());
    client.pipe(upstream).pipe(client);
  });
  server.on("error", error => {
    console.error(`Unable to forward port ${lanPorts[index]}: ${error.code ?? error.message}`);
    process.exit(1);
  });
  server.listen(lanPorts[index], address, () => {
    console.log(`http://${address}:${lanPorts[index]} forwards to 127.0.0.1:${localPort}`);
  });
}
