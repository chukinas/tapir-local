defmodule TapirWeb.BidLive do
  @moduledoc "One bid: its tasks as a list, ticked off one by one."
  use TapirWeb, :live_view

  import TapirWeb.BoardMessages

  alias Tapir.Board
  alias Tapir.Board.TaskList

  @impl true
  def mount(%{"name" => name}, _session, socket) do
    case Board.open_bid(name) do
      {:ok, board} ->
        {:ok, socket |> assign(page_title: name) |> assign_board(board)}

      {:error, reason} ->
        {:ok,
         socket
         |> put_flash(:error, "Couldn't open #{name}. #{message(reason)}")
         |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_event("set_done", %{"uuid" => uuid, "done" => done}, socket) do
    case Board.set_done(socket.assigns.board, uuid, done == "true") do
      {:ok, board} -> {:noreply, socket |> clear_flash() |> assign_board(board)}
      {:error, reason} -> {:noreply, put_flash(socket, :error, message(reason))}
    end
  end

  defp assign_board(socket, board) do
    sections = TaskList.sections(board.document)
    {done, total} = TaskList.progress(sections)
    assign(socket, board: board, sections: sections, done: done, total: total)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-2">
        <.link navigate={~p"/"} class="link link-hover text-sm">← All bids</.link>
        <h1 class="text-2xl font-semibold break-words">{@board.bid_name}</h1>
        <div :if={@total > 0} class="flex items-center gap-3">
          <progress class="progress progress-success" value={@done} max={@total} aria-hidden="true" />
          <span id="progress" class="text-sm whitespace-nowrap">{@done} of {@total} done</span>
        </div>
      </div>

      <p :if={@total == 0} id="no-tasks" class="opacity-70">This bid has no tasks yet.</p>

      <section
        :for={section <- @sections}
        :key={section.id}
        id={section.id}
        class="card bg-base-100 shadow-sm"
      >
        <div class="card-body gap-1 p-4">
          <h2 class="text-lg font-semibold">
            <.tick
              :if={section.box}
              uuid={section.box.uuid}
              done={section.done}
              disabled={section.derived}
              label={section.title}
            />
            <span :if={!section.box} class="px-2">{section.title}</span>
          </h2>
          <ul>
            <li :for={task <- section.tasks} :key={task.uuid}>
              <.tick
                uuid={task.uuid}
                done={task.done}
                label={task.description}
                snooze_until={task.snooze_until}
              />
            </li>
          </ul>
        </div>
      </section>
    </Layouts.app>
    """
  end

  attr :uuid, :string, required: true
  attr :done, :boolean, required: true
  attr :label, :string, required: true
  attr :disabled, :boolean, default: false
  attr :snooze_until, :string, default: nil

  # A button rather than an input, so it only ever shows what was saved.
  defp tick(assigns) do
    ~H"""
    <button
      id={"tick-" <> @uuid}
      type="button"
      role="checkbox"
      aria-checked={to_string(@done)}
      disabled={@disabled}
      title={@disabled && "Every task in this group is done"}
      phx-click="set_done"
      phx-value-uuid={@uuid}
      phx-value-done={to_string(!@done)}
      class="flex w-full items-start gap-3 rounded-field px-2 py-1.5 text-left enabled:cursor-pointer enabled:hover:bg-base-200"
    >
      <span
        class="checkbox checkbox-sm checkbox-success mt-0.5"
        aria-checked={to_string(@done)}
        aria-hidden="true"
      />
      <span class={["min-w-0 grow break-words", @done && "line-through opacity-60"]}>
        {if @label == "", do: "(no description)", else: @label}
      </span>
      <span :if={@snooze_until} class="badge badge-sm badge-ghost mt-1 whitespace-nowrap">
        Snoozed until {@snooze_until}
      </span>
    </button>
    """
  end
end
