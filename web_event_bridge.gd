class_name WebEventBridge
extends RefCounted

const SOURCE := "baobo"
const HOST_SOURCE := "baobo_host"

static var _message_callback: JavaScriptObject
static var _listeners: Array[Callable] = []
static var _listener_ready := false

static func post_event(event_name: String, payload: Dictionary = {}) -> void:
	if not OS.has_feature("web"):
		return

	var message := {
		"source": SOURCE,
		"event": event_name,
		"payload": payload
	}
	var js := "(() => { const message = %s; const target = window.parent || window; target.postMessage(message, '*'); })();" % JSON.stringify(message)
	JavaScriptBridge.eval(js, true)

static func listen(callback: Callable) -> void:
	if not OS.has_feature("web"):
		return
	if not _listeners.has(callback):
		_listeners.append(callback)
	_setup_message_listener()

static func request_init() -> void:
	post_event("init_requested")

static func _setup_message_listener() -> void:
	if _listener_ready:
		return
	_listener_ready = true
	_message_callback = JavaScriptBridge.create_callback(_on_message_received)
	var window = JavaScriptBridge.get_interface("window")
	window.__baoboGodotMessageCallback = _message_callback
	var js := """
		(() => {
			const HOST_SOURCE = "baobo_host";
			const sendToGodot = (message) => {
				if (!window.__baoboGodotMessageCallback || !message) return;
				window.__baoboGodotMessageCallback(JSON.stringify(message));
			};
			const normalizeHostMessage = (data) => {
				if (!data || data.source !== HOST_SOURCE) return null;
				const eventName = data.event || data.type || "";
				const payload = data.payload || data.params || {};
				if (eventName === "init" || eventName === "baobo_init") {
					return { source: HOST_SOURCE, event: "init", payload };
				}
				if (eventName === "platform_decision" || eventName === "platform_decision_result") {
					return { source: HOST_SOURCE, event: "platform_decision", payload };
				}
				return { source: HOST_SOURCE, event: eventName, payload };
			};

			if (!window.__baoboMessageListenerReady) {
				window.__baoboMessageListenerReady = true;
				window.addEventListener("message", (event) => {
					const message = normalizeHostMessage(event.data);
					if (message) sendToGodot(message);
				});
			}
		})();
	"""
	JavaScriptBridge.eval(js, true)

static func _on_message_received(args: Array) -> void:
	if args.is_empty():
		return
	var message = JSON.parse_string(str(args[0]))
	if not (message is Dictionary):
		return
	_listeners = _listeners.filter(func(callback: Callable) -> bool:
		return callback.is_valid()
	)
	for callback in _listeners:
		callback.call(message)
