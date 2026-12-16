defmodule TapirWeb.BidsLive do
  @moduledoc "The home page: every bid, and a form that starts a new one."
  use TapirWeb, :live_view

  import TapirWeb.BoardMessages

  alias Tapir.Board

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, name: "", error: nil)

    case Board.list_bids() do
      {:ok, bids} -> {:ok, assign(socket, bids: bids)}
      {:error, reason} -> {:ok, socket |> assign(bids: []) |> put_flash(:error, message(reason))}
    end
  end

  @impl true
  def handle_event("start", %{"name" => name} = params, socket) do
    name = String.trim(name)

    result =
      if params["start_from"] == "scratch",
        do: Board.new_from_scratch(name),
        else: Board.new_from_checklist(name)

    case result do
      {:ok, _board} ->
        {:noreply, push_navigate(socket, to: ~p"/bids/#{name}")}

      {:error, _reason} when name == "" ->
        {:noreply, assign(socket, name: name, error: "Type a name for the bid.")}

      {:error, reason} ->
        {:noreply, assign(socket, name: name, error: message(reason))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <h1 class="text-2xl font-semibold">Bids</h1>

      <form id="new-bid" phx-submit="start" class="card bg-base-100 shadow-sm">
        <div class="card-body gap-3">
          <label for="new-bid-name" class="card-title text-base">Start a bid</label>
          <input
            id="new-bid-name"
            name="name"
            value={@name}
            placeholder="B26-0000 Project name"
            autocomplete="off"
            aria-describedby={@error && "new-bid-error"}
            class={["input w-full", @error && "input-error"]}
          />
          <p :if={@error} id="new-bid-error" role="alert" class="text-sm text-error">{@error}</p>
          <div class="flex flex-wrap gap-2">
            <button class="btn btn-primary" name="start_from" value="checklist">
              From the checklist
            </button>
            <button class="btn" name="start_from" value="scratch">From scratch</button>
          </div>
        </div>
      </form>

      <ul :if={@bids != []} id="bids" class="list rounded-box bg-base-100 shadow-sm">
        <li :for={bid <- @bids} :key={bid.name}>
          <.link
            navigate={~p"/bids/#{bid.name}"}
            class="list-row items-center rounded-box hover:bg-base-200"
          >
            <span class="list-col-grow font-medium break-words">{bid.name}</span>
            <span class="text-sm opacity-70">{local_time(bid.changed_at)}</span>
          </.link>
        </li>
      </ul>
      <p :if={@bids == []} id="no-bids" class="opacity-70">Bids you start are listed here.</p>
    </Layouts.app>
    """
  end

  defp local_time(changed_at) do
    changed_at
    |> NaiveDateTime.to_erl()
    |> :calendar.universal_time_to_local_time()
    |> NaiveDateTime.from_erl!()
    |> Calendar.strftime("%b %-d, %Y, %-I:%M %p")
  end
end
