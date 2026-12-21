defmodule TapirWeb.BoardComponents do
  @moduledoc """
  Draws a `Tapir.Board.Layout`.

  The board is two layers: an SVG drawing holding the links, boxes, gates and
  the Next Up Band, and above it the task cards, as HTML. The `Board` hook in
  `assets/js/board.js` pans and zooms both together, and glides what moves.
  Whatever leaves the board fades out on its way.
  """
  use TapirWeb, :html

  import Tapir.Board.Layout, only: [n: 1]

  alias Phoenix.LiveView.JS
  alias Tapir.Board.Search

  attr :layout, :map, required: true
  attr :selected, :string, default: nil, doc: "the selected task's uuid"
  attr :selected_link, :any, default: nil, doc: "the selected link's `{from, from_tag, to}`"
  attr :problems, :map, default: %{}, doc: "why each task can't be picked, while picking"
  attr :search, :string, default: nil, doc: "the words being searched for"
  attr :hits, :list, default: [], doc: "the ids of the nodes holding them"
  attr :picks, :map, default: %{}, doc: "each task's place in the Tunnel Vision pick, by id"
  attr :darkened, :boolean, default: false, doc: "Group Tunnel Vision's near-black board"
  attr :draggable, :boolean, default: true, doc: "whether a card can be dragged to a box"

  def board(assigns) do
    nodes = Enum.group_by(assigns.layout.nodes, & &1.kind)
    {over, under} = Enum.split_with(assigns.layout.links, & &1.over)

    assigns =
      assign(assigns,
        boxes: Map.get(nodes, :box, []),
        gates: Map.get(nodes, :gate, []),
        cards: Map.get(nodes, :card, []),
        links_under: under,
        links_over: over
      )

    ~H"""
    <div
      id="board"
      phx-hook="Board"
      data-selected={@selected}
      data-drag={to_string(@draggable)}
      data-band={@layout.band && Enum.map_join([:x, :y, :w, :h], " ", &n(@layout.band[&1]))}
      class={[
        "absolute inset-0 touch-none overflow-hidden",
        if(@darkened,
          do: "bg-[color-mix(in_oklch,var(--color-base-300),black_80%)]",
          else: "bg-base-300"
        )
      ]}
    >
      <svg
        id="board-drawing"
        role="img"
        aria-label="The bid's tasks, laid out left to right"
        class="block size-full cursor-move"
      >
        <defs>
          <marker
            :for={{id, color} <- [{"arrow", "fill-line-strong"}, {"arrow-active", "fill-signal"}]}
            id={id}
            viewBox="0 0 10 10"
            refX="9"
            refY="5"
            markerWidth="7"
            markerHeight="7"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 9 5 L 0 9 z" class={color} />
          </marker>
          <pattern
            id="temporary-stripes"
            width="16"
            height="16"
            patternUnits="userSpaceOnUse"
            patternTransform="rotate(-45)"
          >
            <rect width="16" height="16" class="fill-box" />
            <rect width="8" height="16" class="fill-base-content/9" />
          </pattern>
        </defs>
        <g id="board-view">
          <.link_line
            :for={link <- @links_under}
            :key={link_key(link)}
            link={link}
            selected={selected_link?(link, @selected_link)}
          />
          <.next_up_band :if={@darkened and @layout.band} band={@layout.band} darkened />
          <.box
            :for={box <- @boxes}
            :key={box.id}
            node={box}
            selected={box.id == @selected}
            problem={box.id != @selected && @problems[box.id]}
          />
          <.gate
            :for={gate <- @gates}
            :key={gate.id}
            node={gate}
            search={gate.id in @hits && @search}
            selected={gate.id == @selected}
            problem={gate.id != @selected && @problems[gate.id]}
          />
          <.next_up_band :if={!@darkened and @layout.band} band={@layout.band} />
          <.link_line
            :for={link <- @links_over}
            :key={link_key(link)}
            link={link}
            selected={selected_link?(link, @selected_link)}
          />
          <.box_header
            :for={box <- @boxes}
            :key={box.id}
            node={box}
            search={box.id in @hits && @search}
          />
        </g>
      </svg>
      <div class="pointer-events-none absolute inset-0 overflow-hidden">
        <div id="board-cards" class="absolute top-0 left-0">
          <.card
            :for={card <- @cards}
            :key={card.id}
            node={card}
            search={card.id in @hits && @search}
            selected={card.id == @selected}
            problem={card.id != @selected && @problems[card.id]}
            pick={@picks[card.id]}
          />
        </div>
      </div>
    </div>
    """
  end

  attr :band, :map, required: true
  attr :darkened, :boolean, default: false

  # Over the boxes, or beneath them on Group Tunnel Vision's dark board.
  defp next_up_band(assigns) do
    ~H"""
    <g id="next-up-band" class="pointer-events-none">
      <rect
        x={n(@band.x)}
        y={n(@band.y)}
        width={n(@band.w)}
        height={n(@band.h)}
        rx="12"
        class={if(@darkened, do: "fill-white/10", else: "fill-line-strong/22")}
      />
      <text
        x={n(@band.x + 14)}
        y={n(@band.y + 22)}
        class={[
          "font-mono text-[12px] tracking-[.14em] uppercase",
          if(@darkened, do: "fill-white/50", else: "fill-ink-faint")
        ]}
      >
        Next up
      </text>
    </g>
    """
  end

  # A tag's lines are one link, selected together.
  defp selected_link?(%{tag: nil} = link, ends), do: ends == {link.from, nil, link.to}
  defp selected_link?(%{tag: tag} = link, ends), do: ends == {nil, tag, link.to}

  attr :link, :map, required: true
  attr :selected, :boolean, required: true

  defp link_line(assigns) do
    ~H"""
    <g
      class="group"
      data-link={link_key(@link)}
      data-selected={@selected}
      phx-remove={fade_out()}
      phx-click="select_link"
      phx-value-from={@link.from}
      phx-value-tag={@link.tag}
      phx-value-to={@link.to}
    >
      <path
        d={@link.path}
        marker-end="url(#arrow)"
        class={[
          "fill-none stroke-line-strong stroke-[1.5] opacity-75",
          "group-hover:stroke-signal group-hover:stroke-[2.25] group-hover:opacity-100",
          "group-hover:[marker-end:url(#arrow-active)]",
          "group-data-selected:stroke-signal group-data-selected:stroke-3 group-data-selected:opacity-100",
          "group-data-selected:[marker-end:url(#arrow-active)]",
          cond do
            @link.temporary -> "[stroke-dasharray:1.5_5] [stroke-linecap:round]"
            @link.tag -> "[stroke-dasharray:6_3_1.5_3]"
            @link.back -> "[stroke-dasharray:5_4]"
            true -> nil
          end
        ]}
      />
      <path d={@link.path} class="fill-none stroke-transparent stroke-16 cursor-pointer">
        <title>{@link.title}{link_note(@link)}</title>
      </path>
    </g>
    """
  end

  defp link_key(link), do: "#{link.tag}|#{link.from}|#{link.to}"

  # Over the first half of the glide, so it is gone before things settle.
  defp fade_out do
    JS.transition({"transition-opacity duration-240 ease-out", "", "opacity-0!"}, time: 240)
  end

  defp link_note(%{temporary: true}), do: "  (temporary)"
  defp link_note(%{tag: nil}), do: nil
  defp link_note(%{tag: tag}), do: "  (tag: #{tag})"

  attr :node, :map, required: true
  attr :selected, :boolean, required: true
  attr :problem, :any, required: true, doc: "why it can't be picked, if it can't"

  defp box(assigns) do
    ~H"""
    <rect
      id={dom_id(@node)}
      {position(@node)}
      {select_events(@node)}
      phx-remove={fade_out()}
      x={n(@node.x)}
      y={n(@node.y)}
      width={n(@node.w)}
      height={n(@node.h)}
      rx="11"
      class={[
        "data-[drop=accept]:stroke-signal data-[drop=accept]:fill-signal-box",
        "data-[drop=accept]:[stroke-width:calc(3px*var(--unzoom,1))]",
        "data-[drop=refuse]:opacity-40",
        if(@selected, do: ["stroke-signal", selected_stroke(3)], else: "stroke-[1.5]"),
        "cursor-pointer",
        (@node.snoozed or @problem) && "opacity-40",
        @node.temporary_box && "[stroke-dasharray:7_4]",
        (@node.temporary_box and !@selected) && "stroke-signal/55",
        cond do
          @node.temporary_box -> "fill-signal-box"
          @node.temporary -> "fill-[url(#temporary-stripes)]"
          true -> "fill-box"
        end,
        (!@selected and !@node.temporary_box) && "stroke-line-strong",
        @node.done && "[stroke-dasharray:4_3]"
      ]}
    />
    """
  end

  # A box's title is drawn over every link and box.
  attr :node, :map, required: true
  attr :search, :any, default: nil, doc: "words to mark, if it holds them"

  defp box_header(assigns) do
    ~H"""
    <g
      id={dom_id(@node) <> "-header"}
      data-header-of={@node.id}
      transform={"translate(#{n(@node.x)} #{n(@node.y)})"}
      {select_events(@node)}
      phx-remove={fade_out()}
      class={["cursor-pointer", @node.snoozed && "opacity-40"]}
    >
      <g
        :if={@node.temporary_box}
        id={dom_id(@node) <> "-add"}
        transform="translate(14 13)"
        role="button"
        aria-label={"Add a task to " <> @node.description}
        tabindex="0"
        phx-click="add_to_group"
        phx-value-group={@node.description}
        class="group cursor-pointer outline-none"
      >
        <title>Add a task to this group</title>
        <rect
          width="15"
          height="15"
          rx="3.5"
          class="fill-base-100 stroke-signal stroke-[1.25] group-hover:fill-signal group-focus-visible:stroke-2"
        />
        <path
          d="M 7.5 3.8 v 7.4 M 3.8 7.5 h 7.4"
          class="stroke-signal stroke-[1.6] [stroke-linecap:round] group-hover:stroke-base-100"
        />
      </g>
      <g
        :if={!@node.temporary_box}
        id={"tick-" <> @node.id}
        transform="translate(14 13)"
        role="checkbox"
        aria-checked={to_string(@node.done)}
        aria-disabled={to_string(@node.done_by_members)}
        aria-label={@node.description}
        tabindex={if(@node.done_by_members, do: "-1", else: "0")}
        {tick_events(@node)}
        class={["group outline-none", !@node.done_by_members && "cursor-pointer"]}
      >
        <title>
          {if @node.done_by_members,
            do: "Everything inside this box is finished",
            else: "Mark complete"}
        </title>
        <rect
          width="15"
          height="15"
          rx="3.5"
          class={[
            "stroke-[1.25] group-focus-visible:stroke-signal group-focus-visible:stroke-2",
            if(@node.done,
              do: "fill-finished stroke-finished",
              else: "fill-base-100 stroke-line-strong"
            ),
            if(@node.done_by_members, do: "opacity-55", else: "group-hover:stroke-signal")
          ]}
        />
        <path
          :if={@node.done}
          d="M 3.5 8 L 6.4 11 L 11.5 4.4"
          class="fill-none stroke-base-100 stroke-2 [stroke-linecap:round] [stroke-linejoin:round]"
        />
      </g>
      <text class={[
        "font-semibold text-[length:calc(14px*var(--label-growth,1))]",
        cond do
          @node.done -> "fill-ink-faint line-through"
          @node.temporary_box -> "fill-signal-ink"
          true -> "fill-base-content"
        end
      ]}>
        <tspan
          :for={{line, index} <- Enum.with_index(@node.text.title)}
          x="36"
          y={if(index == 0, do: "26")}
          dy={if(index > 0, do: "1.2857em")}
        >
          {marked(line, @search, "tspan")}
        </tspan>
      </text>
      <.header_note
        lines={@node.text.details}
        top={@node.header.details_top}
        node={@node}
        search={@search}
        field="details"
      />
      <line
        :if={@node.text.details != [] and @node.text.notes != []}
        x1="14"
        x2={n(@node.w - 14)}
        y1={@node.header.notes_top - 9}
        y2={@node.header.notes_top - 9}
        class="stroke-base-300"
      />
      <.header_note
        lines={@node.text.notes}
        top={@node.header.notes_top}
        node={@node}
        search={@search}
        field="notes"
        faint
      />
    </g>
    """
  end

  attr :lines, :list, required: true
  attr :top, :integer, required: true
  attr :node, :map, required: true
  attr :field, :string, required: true
  attr :faint, :boolean, default: false
  attr :search, :any, default: nil, doc: "words to mark, if it holds them"

  defp header_note(assigns) do
    ~H"""
    <g :for={{line, index} <- Enum.with_index(@lines)}>
      <text
        phx-no-format
        x={n(23 + line.left)}
        y={@top + 2 + index * 13}
        class={[
          "font-mono text-[10.5px] whitespace-pre",
          cond do
            @node.done -> "fill-ink-faint"
            @faint -> "fill-ink-soft"
            true -> "fill-base-content"
          end
        ]}
      >{marked(line.text, @search, "tspan")}</text>
      <g
        :if={line.box}
        transform={"translate(#{n(23 + line.box.left)} #{@top - 7 + index * 13})"}
        role="checkbox"
        aria-checked={to_string(line.box.ticked)}
        aria-label={line.text}
        tabindex="0"
        {item_events(@node, @field, line)}
        class="cursor-pointer stroke-ink-soft outline-none hover:stroke-signal focus-visible:stroke-signal"
      >
        <rect
          width="10"
          height="10"
          rx="2"
          class={if(line.box.ticked, do: "fill-ink-soft", else: "fill-base-100")}
        />
        <path
          :if={line.box.ticked}
          d="M 2.2 5.2 L 4.3 7.4 L 7.9 2.8"
          class="fill-none stroke-base-100 stroke-[1.6]"
        />
      </g>
    </g>
    """
  end

  attr :node, :map, required: true
  attr :selected, :boolean, required: true
  attr :problem, :any, required: true
  attr :search, :any, default: nil, doc: "words to mark, if it holds them"

  defp gate(assigns) do
    ~H"""
    <g
      id={dom_id(@node)}
      {position(@node)}
      {select_events(@node)}
      phx-remove={fade_out()}
      tabindex="0"
      role="button"
      aria-label={@node.description}
      transform={"translate(#{n(@node.x)} #{n(@node.y)})"}
      class={["cursor-pointer", (@node.snoozed or @problem) && "opacity-40"]}
    >
      <title>{@problem || @node.description}</title>
      <circle
        cx={n(@node.w / 2)}
        cy={n(@node.h / 2)}
        r={n(@node.w / 2 - 1)}
        class={[
          "fill-gate",
          if(@selected, do: selected_stroke(4), else: "stroke-[1.75]"),
          if(@node.temporary or @selected, do: "stroke-signal", else: "stroke-primary"),
          @node.temporary && "[stroke-dasharray:7_4]",
          @node.cleared && "opacity-50 [stroke-dasharray:4_3]"
        ]}
      />
      <text
        y={n(@node.h / 2)}
        text-anchor="middle"
        class={[
          "font-semibold text-[length:calc(14px*var(--label-growth,1))]",
          if(@node.cleared, do: "fill-ink-faint", else: "fill-base-content")
        ]}
      >
        <%!-- In ems, so the label stays centred as it grows. --%>
        <tspan
          :for={{line, index} <- Enum.with_index(@node.text.title)}
          x={n(@node.w / 2)}
          dy={if(index == 0, do: first_line_offset(@node.text.title), else: "1.2857em")}
        >
          {marked(line, @search, "tspan")}
        </tspan>
      </text>
    </g>
    """
  end

  # The selected box or gate: its outline and glow keep their size on screen
  # at any zoom.
  defp selected_stroke(width) do
    [
      "[stroke-width:calc(#{width}px*var(--unzoom,1))]",
      "[filter:drop-shadow(0_0_calc(8px*var(--unzoom,1))_color-mix(in_srgb,var(--color-signal)_55%,transparent))]"
    ]
  end

  defp first_line_offset(lines), do: "#{n((5 - (length(lines) - 1) * 9) / 14)}em"

  attr :node, :map, required: true
  attr :selected, :boolean, required: true
  attr :problem, :any, required: true
  attr :search, :any, default: nil, doc: "words to mark, if it holds them"
  attr :pick, :integer, default: nil, doc: "its place in the Tunnel Vision pick"

  defp card(assigns) do
    ~H"""
    <div
      id={dom_id(@node)}
      {position(@node)}
      {select_events(@node)}
      phx-remove={fade_out()}
      tabindex="0"
      role="group"
      aria-label={@node.description}
      title={@problem || @node.description}
      style={"width:#{n(@node.w)}px;height:#{n(@node.h)}px;transform:translate(#{n(@node.x)}px,#{n(@node.y)}px)"}
      class={[
        "card pointer-events-auto absolute top-0 left-0 cursor-pointer bg-card",
        "data-dragging:pointer-events-none data-dragging:z-10 data-dragging:opacity-90",
        "focus-visible:outline-2 focus-visible:outline-signal",
        if(@selected,
          do:
            "outline-solid outline-signal outline-[length:calc(3px*var(--unzoom,1))] shadow-[0_0_calc(18px*var(--unzoom,1))_calc(4px*var(--unzoom,1))_color-mix(in_srgb,var(--color-signal)_55%,transparent)]",
          else: "shadow-md"
        ),
        @node.temporary &&
          "bg-[image:repeating-linear-gradient(-45deg,color-mix(in_srgb,var(--color-base-content)_9%,transparent)_0_8px,transparent_8px_16px)]",
        (@node.snoozed or @problem) && "opacity-40"
      ]}
    >
      <span
        :if={@pick}
        id={"tunnel-vision-pick-" <> @node.id}
        class="badge absolute -top-2.5 -right-2.5 badge-sm font-semibold badge-error"
        aria-label={"Picked #{@pick}"}
      >
        {@pick}
      </span>
      <div class="card-body gap-2 p-3">
        <div class="flex items-start gap-2">
          <button
            id={"tick-" <> @node.id}
            type="button"
            role="checkbox"
            aria-checked={to_string(@node.done)}
            aria-label={@node.description}
            title={
              if(@node.done_by_members,
                do: "Everything inside this box is finished",
                else: "Mark complete"
              )
            }
            disabled={@node.done_by_members}
            {tick_events(@node)}
            class={[
              "checkbox checkbox-xs mt-px",
              !@node.done && "bg-card",
              @node.temporary && "shadow-sm"
            ]}
          />
          <div class={[
            "text-[14px] leading-[18px] font-medium",
            @node.done && "line-through"
          ]}>
            <div :for={line <- @node.text.title} class="whitespace-pre" phx-no-format>{marked(line, @search, "mark")}</div>
          </div>
        </div>
        <.card_note
          :if={@node.text.details != []}
          node={@node}
          search={@search}
          field="details"
          lines={@node.text.details}
        />
        <.card_note
          :if={@node.text.notes != []}
          node={@node}
          search={@search}
          field="notes"
          lines={@node.text.notes}
          class={["opacity-70", @node.text.details != [] && "border-t border-base-300 pt-2"]}
        />
      </div>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :field, :string, required: true
  attr :lines, :list, required: true
  attr :class, :any, default: nil
  attr :search, :any, default: nil, doc: "words to mark, if it holds them"

  defp card_note(assigns) do
    ~H"""
    <div class={["pl-[9px] font-mono text-[10.5px] leading-[13px]", @class]}>
      <div
        :for={line <- @lines}
        class="relative h-[13px]"
        style={"padding-left:#{n(line.left)}px"}
      >
        <button
          :if={line.box}
          type="button"
          role="checkbox"
          aria-label={line.text}
          {item_events(@node, @field, line)}
          class="checkbox absolute top-px size-[11px] rounded-sm p-px"
          style={"left:#{n(line.box.left)}px"}
          aria-checked={to_string(line.box.ticked)}
        /><span class="whitespace-pre">{marked(line.text, @search, "mark")}</span>
      </div>
    </div>
    """
  end

  # The line, with the words searched for marked in it: on a card by a
  # background, in the drawing, which has none, by a thick stroke behind them.
  defp marked(text, search, _tag) when search in [nil, false, ""], do: text

  defp marked(text, search, tag) do
    class =
      if tag == "mark",
        do: "rounded-sm bg-warning text-warning-content",
        else: "stroke-warning stroke-[5px] [stroke-linejoin:round] [paint-order:stroke]"

    pieces =
      for {piece, match?} <- Search.pieces(text, search) do
        {:safe, piece} = Phoenix.HTML.html_escape(piece)
        if match?, do: [~s(<#{tag} class="#{class}">), piece, "</#{tag}>"], else: piece
      end

    {:safe, pieces}
  end

  # What the hook reads to frame the board and hold a card still.
  defp position(node) do
    %{
      "data-node" => node.id,
      "data-box" => node.drawn_in,
      "data-x" => n(node.x),
      "data-y" => n(node.y),
      "data-w" => n(node.w),
      "data-h" => n(node.h)
    }
  end

  # A temporary group is only drawn: it goes by its name.
  defp select_events(%{temporary_box: true, description: name}),
    do: %{"phx-click" => "select_group", "phx-value-group" => name}

  defp select_events(node), do: %{"phx-click" => "select", "phx-value-uuid" => node.id}

  defp item_events(node, field, line) do
    %{
      "phx-click" => "toggle_item",
      "phx-value-uuid" => node.id,
      "phx-value-field" => field,
      "phx-value-line" => line.box.line
    }
  end

  defp tick_events(%{done_by_members: true}), do: %{}

  defp tick_events(node) do
    %{
      "phx-click" => "set_done",
      "phx-value-uuid" => node.id,
      "phx-value-done" => to_string(not node.done)
    }
  end

  # A temporary group's name can hold anything, spaces included.
  defp dom_id(%{temporary_box: true, description: name}) do
    "temporary-group-" <> Base.url_encode64(name, padding: false)
  end

  defp dom_id(node), do: "node-" <> node.id
end
