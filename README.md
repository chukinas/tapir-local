# Tapir

The app runs in Docker, with Docker Desktop started first.

* Start it with `docker compose up`, then visit [`localhost:4000`](http://localhost:4000). The first start takes a few minutes.
* Stop it with Ctrl+C, or `docker compose down` from another terminal.
* Run the tests with `docker compose run --rm -e MIX_ENV=test web mix test`.

Edits to the code reload the open page. The server is reachable from this PC only.

Ready to run in production? Please [check our deployment guides](https://phoenix.hexdocs.pm/deployment.html).

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://phoenix.hexdocs.pm/overview.html
* Docs: https://phoenix.hexdocs.pm
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
