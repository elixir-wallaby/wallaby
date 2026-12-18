defmodule Wallaby.BrowserTest do
  use ExUnit.Case

  import Wallaby.SettingsTestHelpers

  alias Wallaby.Browser
  alias Wallaby.Element
  alias Wallaby.NoBaseUrlError
  alias Wallaby.Session
  alias Wallaby.StaleReferenceError

  defmodule TestDriver do
    use Agent

    def start_link(_opts) do
      Agent.start_link(fn -> [] end, name: __MODULE__)
    end

    def visit(%Session{} = session, path) do
      Agent.update(__MODULE__, fn visits ->
        [path | visits]
      end)

      session
    end

    def assert_visited(url) do
      unless Enum.member?(visits(), url) do
        raise ExUnit.AssertionError,
              """
              #{inspect(url)} was not visited.

              Visited urls:
              #{visits() |> Enum.map_join("\n", fn v -> "  #{inspect(v)}" end)}
              """
      end
    end

    defp visits do
      Agent.get(__MODULE__, fn visits -> visits end)
    end
  end

  defmodule BodyDriver do
    use Agent

    def start_link(steps) do
      Agent.start_link(fn -> %{steps: steps, reads: [], lookups: 0} end, name: __MODULE__)
    end

    def find_elements(%Session{}, {:css, "body"}) do
      Agent.get_and_update(__MODULE__, fn state ->
        {delay, steps} = Keyword.pop(state.steps, :lookup_delay, 0)
        if delay > 0, do: Process.sleep(delay)
        [{id, _} | _] = steps
        state = %{state | steps: steps}
        elements = if id == :missing, do: [], else: [%Element{id: id, driver: __MODULE__}]
        {{:ok, elements}, %{state | lookups: state.lookups + 1}}
      end)
    end

    def displayed(%Element{id: :stale_visibility}), do: {:error, :stale_reference}
    def displayed(%Element{}), do: {:ok, true}

    def text(%Element{id: id}) do
      Agent.get_and_update(__MODULE__, fn %{steps: [{^id, response} | rest]} = state ->
        steps = if rest == [], do: state.steps, else: rest
        if id == :slow_body, do: Process.sleep(300)
        {response, %{state | steps: steps, reads: [id | state.reads]}}
      end)
    end

    def calls do
      Agent.get(__MODULE__, fn state -> {state.lookups, Enum.reverse(state.reads)} end)
    end
  end

  describe "body text" do
    setup do
      {:ok, session: session_for_driver(BodyDriver)}
    end

    test "text reads the replacement body", %{session: session} do
      start_supervised!({BodyDriver, [a: {:error, :stale_reference}, b: {:ok, "Welcome back"}]})
      assert Browser.text(session) == "Welcome back"
      assert BodyDriver.calls() == {2, [:a, :b]}
    end

    test "has_text? checks the replacement body", %{session: session} do
      start_supervised!({BodyDriver, [a: {:error, :stale_reference}, b: {:ok, "Welcome back"}]})
      assert Browser.has_text?(session, "Welcome")
      assert BodyDriver.calls() == {2, [:a, :b]}
    end

    test "reads a stable body once", %{session: session} do
      start_supervised!({BodyDriver, [a: {:ok, "Ready"}]})
      assert Browser.text(session) == "Ready"
      assert BodyDriver.calls() == {1, [:a]}
    end

    test "rechecks the body after a mismatch", %{session: session} do
      start_supervised!({BodyDriver, [a: {:ok, "Loading"}, a: {:ok, "Welcome back"}]})
      assert Browser.has_text?(session, "back")
      assert BodyDriver.calls() == {1, [:a, :a]}
    end

    test "starts the text wait window after a slow body lookup", %{session: session} do
      ensure_setting_is_reset(:wallaby, :max_wait_time)
      Application.put_env(:wallaby, :max_wait_time, 200)
      start_supervised!({BodyDriver, [lookup_delay: 220, a: {:ok, "Loading"}, a: {:ok, "Ready"}]})

      assert Browser.has_text?(session, "Ready")
      assert BodyDriver.calls() == {1, [:a, :a]}
    end

    @tag timeout: 1000
    test "returns false when the substring stays absent", %{session: session} do
      short_wait_time()
      start_supervised!({BodyDriver, [a: {:ok, "Loading"}]})
      refute Browser.has_text?(session, "Welcome")
    end

    @tag timeout: 1000
    test "both session calls raise when every body read is stale", %{session: session} do
      short_wait_time()
      start_supervised!({BodyDriver, [a: {:error, :stale_reference}]})
      assert_raise StaleReferenceError, fn -> Browser.text(session) end
      assert_raise StaleReferenceError, fn -> Browser.has_text?(session, "Welcome") end
    end

    @tag timeout: 1000
    test "times out when each replacement goes stale during visibility checks", %{
      session: session
    } do
      short_wait_time()
      start_supervised!({BodyDriver, [a: {:error, :stale_reference}, stale_visibility: :unread]})
      assert_raise StaleReferenceError, fn -> Browser.text(session) end
      {lookups, [:a]} = BodyDriver.calls()
      assert lookups > 2
    end

    test "a missing replacement only waits for the remaining text deadline", %{session: session} do
      ensure_setting_is_reset(:wallaby, :max_wait_time)
      Application.put_env(:wallaby, :max_wait_time, 500)
      start_supervised!({BodyDriver, [slow_body: {:error, :stale_reference}, missing: :unread]})

      started = System.monotonic_time(:millisecond)
      assert_raise Wallaby.QueryError, fn -> Browser.text(session) end
      assert System.monotonic_time(:millisecond) - started < 700
    end

    test "propagates unrelated text errors immediately", %{session: session} do
      start_supervised!({BodyDriver, [a: {:error, :driver_failure}]})
      assert_raise RuntimeError, ":driver_failure", fn -> Browser.text(session) end
      assert BodyDriver.calls() == {1, [:a]}
    end

    test "propagates staleness from a caller-supplied element without looking up the body" do
      start_supervised!({BodyDriver, [a: {:error, :stale_reference}]})
      element = %Element{id: :a, driver: BodyDriver}
      assert_raise StaleReferenceError, fn -> Browser.has_text?(element, "Welcome") end
      assert BodyDriver.calls() == {0, [:a]}
    end
  end

  defp short_wait_time do
    ensure_setting_is_reset(:wallaby, :max_wait_time)
    Application.put_env(:wallaby, :max_wait_time, 20)
  end

  describe "visit/2" do
    setup do
      ensure_setting_is_reset(:wallaby, :base_url)
      start_supervised!(TestDriver)
      :ok
    end

    test "relative path without leading slash, base url with trailing slash" do
      Application.put_env(:wallaby, :base_url, "http://example.com/")

      session = session_for_driver(TestDriver)
      Browser.visit(session, "form.html")

      TestDriver.assert_visited("http://example.com/form.html")
    end

    test "relative path with leading slash, base url no trailing slash" do
      Application.put_env(:wallaby, :base_url, "http://example.com")

      session = session_for_driver(TestDriver)
      Browser.visit(session, "/form.html")

      TestDriver.assert_visited("http://example.com/form.html")
    end

    test "relative path without leading slash, base url no trailing slash" do
      Application.put_env(:wallaby, :base_url, "http://example.com")

      session = session_for_driver(TestDriver)
      Browser.visit(session, "form.html")

      TestDriver.assert_visited("http://example.com/form.html")
    end

    test "relative path with leading slash, base url trailing slash" do
      Application.put_env(:wallaby, :base_url, "http://example.com/")

      session = session_for_driver(TestDriver)
      Browser.visit(session, "/form.html")

      TestDriver.assert_visited("http://example.com/form.html")
    end

    test "relative path with leading slash, base url ending in /api" do
      Application.put_env(:wallaby, :base_url, "https://example.com:9090/api/")

      session = session_for_driver(TestDriver)
      Browser.visit(session, "/form.html?something=2")

      TestDriver.assert_visited("https://example.com:9090/api/form.html?something=2")
    end

    test "relative url when the base_url isn't configured" do
      Application.delete_env(:wallaby, :base_url)

      assert_raise NoBaseUrlError, fn ->
        session = session_for_driver(TestDriver)
        Browser.visit(session, "/form.html")
      end
    end

    test "absolute url when the base_url isn't configured" do
      Application.delete_env(:wallaby, :base_url)
      uri = "https://example.com:9090/api/form.html"

      session = session_for_driver(TestDriver)
      Browser.visit(session, uri)

      TestDriver.assert_visited(uri)
    end

    test "absolute url when the base_url is configured" do
      Application.put_env(:wallaby, :base_url, "http://example.org:5555/test")
      uri = "https://example.com:9090/api/form.html"

      session = session_for_driver(TestDriver)
      Browser.visit(session, uri)

      TestDriver.assert_visited(uri)
    end
  end

  describe "retry/2" do
    test "returns a valid result" do
      assert Browser.retry(fn -> {:ok, []} end) == {:ok, []}
    end

    test "it retries if the dom element is stale" do
      {:ok, agent} = Agent.start_link(fn -> {:error, :stale_reference} end)

      run_query = fn ->
        Agent.get_and_update(agent, fn initial ->
          {initial, {:ok, []}}
        end)
      end

      assert Browser.retry(run_query)
    end

    test "it retries until time runs out" do
      assert Browser.retry(fn -> {:error, :some_error} end) == {:error, :some_error}
    end
  end

  defp session_for_driver(driver) do
    %Session{driver: driver}
  end
end
