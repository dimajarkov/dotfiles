# MCP turns two: the November Claude update and the stateless protocol

## Which “MCP 2”?

On November 24, 2026, the maintainers published [Two Years of MCP Builders](https://blog.modelcontextprotocol.io/posts/mcp-turns-two/), marking the protocol's second birthday, not announcing a protocol numbered 2.0.
On the same day, Anthropic [announced new Claude and Claude Code capabilities](https://claude.com/resources/articles/skills-over-mcp-tasks-and-more), which is a plausible reason for the current attention, though a specific viral post was not supplied.
The latest published core revision is [`2026-07-28`](https://modelcontextprotocol.io/specification/latest/changelog); the maintainers [target `2027-03-30`](https://blog.modelcontextprotocol.io/posts/mcp-release-cycle/) for the next one.
Some uses of “v2” instead refer to a library, such as the [TypeScript SDK discussed by Cloudflare](https://blog.cloudflare.com/mcp-v2/).
[Parallel MCP 2.0](https://parallel.ai/blog/parallel-mcp-2) is a separate product release for a web research server, not a protocol version.

## The mental model

[MCP is an open protocol](https://modelcontextprotocol.io/docs/learn/architecture) that lets an AI app discover and call tools, read resources, and retrieve reusable prompt templates from a separate program.
For example, an issue tracker can expose a `search_issues` tool with a typed input schema, while different AI apps can use the same server without each implementing the issue tracker's API.
On the wire, the client discovers functions with `tools/list` and invokes one with `tools/call`; MCP does not decide when the model should call it or replace the service's permission checks.
A server can run as a local process over stdio or remotely over Streamable HTTP.

## What's newly visible in Claude

| Capability | Practical meaning | November 24 status |
| --- | --- | --- |
| [Skills over MCP](https://modelcontextprotocol.io/extensions/skills/overview) | A server ships instructions for using its tools well, not just a list of functions. | Public beta in Claude and Claude Code, with plan restrictions. |
| [Tasks](https://modelcontextprotocol.io/extensions/tasks/overview) | A long-running job returns a task ID; the client can check progress and fetch the result later. | Generally available on Claude and Claude Code Pro, Max, and Ultra; rolling out to Team and Enterprise. |
| [Elicitation](https://modelcontextprotocol.io/specification/2026-07-28/client/elicitation) | The server asks for missing information or confirmation through the client before continuing. | Same Claude rollout as Tasks. |
| [File Uploads](https://github.com/modelcontextprotocol/experimental-ext-file-uploads) | Files can go to the server without loading their contents into the model's context. | Announced as rolling out soon, not generally available at the announcement. |

Source for rollout: [Anthropic's announcement](https://claude.com/resources/articles/skills-over-mcp-tasks-and-more).
These are not guaranteed features of every MCP integration; check the [extension support matrix](https://modelcontextprotocol.io/extensions/client-matrix) and the specific server.
The maintainers also highlight [MCP Apps](https://blog.modelcontextprotocol.io/posts/2026-01-26-mcp-apps/) for interactive UI and [Events in beta](https://modelcontextprotocol.io/extensions/events/overview) for workflows that react to external events.

## The core change for developers

The [July revision](https://modelcontextprotocol.io/specification/latest/changelog) removed the mandatory initialization handshake and protocol-level HTTP sessions.
Requests carry protocol version and client capabilities, and a client can optionally call `server/discover` to learn what the server supports.
An ordinary request can land on any instance behind a load balancer without routing back to the instance that handled a previous request.
Stateless describes the protocol, not the application: a server can still keep a database or return an explicit handle for work that spans calls.
When the server needs input, the [multi-round-trip pattern](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/mrtr) lets it return `input_required`; the client gathers the answer and retries with it rather than keeping the original transport session open.

## A learning path

1. Read the [architecture example](https://modelcontextprotocol.io/docs/learn/architecture#example) and trace `server/discover`, `tools/list`, and `tools/call`.
2. Use the [MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector) against a trusted read-only server or a local toy tool, such as `get_weather(city)` with fixed data.
3. Watch the request and response directly in Inspector before trying the tool in an AI app; this separates what MCP sends from what the model decides.
4. Read the [July changelog](https://modelcontextprotocol.io/specification/latest/changelog) if you plan to build or migrate a server, then pick one optional extension rather than treating the whole list as a baseline.
