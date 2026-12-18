defmodule Tapir.Board.Link do
  @moduledoc """
  A link between two tasks. It starts at either one task (`from`) or every
  task carrying a tag (`from_tag`). `source` is the edge as read.
  """

  @enforce_keys [:to]
  defstruct [:from, :from_tag, :to, :source, temporary: false]
end
