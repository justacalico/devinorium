use serde_json::{json, Value};

pub const PROTOCOL_VERSION: &str = "2025-06-18";

pub fn tools() -> Vec<Value> {
    vec![
        tool(
            "devinorium_capabilities",
            "Discover configured provider instances, models, runtime capabilities, and the permission ceilings of this orchestration grant. Call this only when intentionally choosing a provider or model different from the current thread.",
            json!({"type":"object","properties":{
                "provider_id":{"type":"string"},
                "include_disabled":{"type":"boolean","default":false}
            }}),
        ),
        tool(
            "devinorium_project_list",
            "List projects owned by the same user, with environment and satellite metadata. Results are paginated.",
            page_schema(json!({"query":{"type":"string"}})),
        ),
        tool(
            "devinorium_project_get",
            "Read one project by id or exact name.",
            json!({"type":"object","properties":{
                "project_id":{"type":"integer"},
                "name":{"type":"string"}
            }}),
        ),
        tool(
            "devinorium_thread_list",
            "List threads owned by the same user. Filter by project, provider, status, title, or update time. Results are paginated.",
            page_schema(json!({
                "project_id":{"type":"integer"},
                "provider_id":{"type":"string"},
                "status":{"type":"string","enum":["idle","running","working","attention","completed","failed","stopped"]},
                "title_contains":{"type":"string"},
                "updated_since":{"type":"string","format":"date-time"}
            })),
        ),
        tool(
            "devinorium_thread_search",
            "Search message content across the user's threads. Returns matching threads with bounded excerpts and pagination.",
            page_schema_required(json!({
                "query":{"type":"string"},
                "project_id":{"type":"integer"}
            }), vec!["query"]),
        ),
        tool(
            "devinorium_thread_read",
            "Read a thread's metadata, live run state, and a bounded page of messages. Use before_message_id or after_message_id to page. Message parts are omitted unless include_parts is true.",
            json!({"type":"object","properties":{
                "thread_id":{"type":"string"},
                "before_message_id":{"type":"integer"},
                "after_message_id":{"type":"integer"},
                "limit":{"type":"integer","minimum":1,"maximum":100,"default":20},
                "include_parts":{"type":"boolean","default":false}
            },"required":["thread_id"]}),
        ),
        tool(
            "devinorium_thread_launch",
            "Create a thread and start work on it. project_id defaults to the current thread's project. Omitted provider and model settings inherit the current thread; set them only when intentionally choosing different ones. Provider, permission mode, and interaction mode cannot exceed the current run's ceilings. Set wait to true for a bounded synchronous wait.",
            json!({"type":"object","properties":{
                "project_id":{"type":"integer"},
                "prompt":{"type":"string"},
                "title":{"type":"string"},
                "provider_id":{"type":"string"},
                "model":{"type":"string"},
                "reasoning_effort":{"type":"string"},
                "permission_mode":{"type":"string","enum":["normal","accept-edits","smart","bypass"]},
                "interaction_mode":{"type":"string","enum":["ask","plan","code"]},
                "branch":{"type":"string"},
                "worktree_path":{"type":"string"},
                "wait":{"type":"boolean","default":false},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000},
                "idempotency_key":{"type":"string"}
            },"required":["prompt"]}),
        ),
        tool(
            "devinorium_thread_create_batch",
            "Create up to four independent threads in one call. Each item uses the same fields as devinorium_thread_launch, including inheriting the current provider and model when they are omitted. Results are per item; retries with the batch idempotency key replay completed launches instead of duplicating them.",
            json!({"type":"object","properties":{
                "threads":{"type":"array","minItems":1,"maxItems":4,"items":{"type":"object","properties":{
                    "project_id":{"type":"integer"},
                    "prompt":{"type":"string"},
                    "title":{"type":"string"},
                    "provider_id":{"type":"string"},
                    "model":{"type":"string"},
                    "reasoning_effort":{"type":"string"},
                    "permission_mode":{"type":"string","enum":["normal","accept-edits","smart","bypass"]},
                    "interaction_mode":{"type":"string","enum":["ask","plan","code"]},
                    "branch":{"type":"string"},
                    "worktree_path":{"type":"string"},
                    "wait":{"type":"boolean","default":false},
                    "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000},
                    "idempotency_key":{"type":"string"}
                },"required":["prompt"]}},
                "wait":{"type":"boolean","default":false},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000},
                "idempotency_key":{"type":"string"}
            },"required":["threads"]}),
        ),
        tool(
            "devinorium_thread_send",
            "Send a follow-up prompt to an existing thread owned by the same user. Use client_message_id to make retries idempotent. Set wait to true for a bounded synchronous wait.",
            json!({"type":"object","properties":{
                "thread_id":{"type":"string"},
                "prompt":{"type":"string"},
                "interaction_mode":{"type":"string","enum":["ask","plan","code"]},
                "wait":{"type":"boolean","default":false},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000},
                "client_message_id":{"type":"string","maxLength":64}
            },"required":["thread_id","prompt"]}),
        ),
        tool(
            "devinorium_thread_wait",
            "Wait for a thread's active run to finish, up to a bounded timeout. Returns status, latest result, error output, run state, and a deep link.",
            json!({"type":"object","properties":{
                "thread_id":{"type":"string"},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000}
            },"required":["thread_id"]}),
        ),
        tool(
            "devinorium_thread_stop",
            "Stop a thread's active run and wait briefly for cancellation to settle.",
            json!({"type":"object","properties":{
                "thread_id":{"type":"string"},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":10000}
            },"required":["thread_id"]}),
        ),
        tool(
            "devinorium_browser_open_tab",
            "Open a tab in the user's browser panel for the current thread. The browser is human-controlled: this returns only tab control state and cannot read page contents, metadata, screenshots, accessibility trees, or DOM state. If panel_open is false, ask the user to open the browser panel.",
            json!({"type":"object","properties":{
                "url":{"type":"string","description":"HTTP or HTTPS URL to open. Omit it to open the browser home page."}
            }}),
        ),
        tool(
            "devinorium_browser_close_tab",
            "Close a tab in the user's browser panel for the current thread. Use a tab id returned by browser_open_tab; omit tab_id to close the active tab. This returns only the closed tab id.",
            json!({"type":"object","properties":{
                "tab_id":{"type":"string"}
            }}),
        ),
        tool(
            "devinorium_computer_status",
            "Check whether desktop control is enabled, which monitors exist, and whether this thread currently owns the desktop. This does not claim ownership.",
            json!({"type":"object","properties":{}}),
        ),
        tool(
            "devinorium_computer_screenshot",
            "Capture the desktop of the machine running this thread as an image. The first screenshot claims exclusive desktop ownership for this thread. The image may be scaled; convert image positions into input coordinates with coordinate_width / width and coordinate_height / height, then add the monitor x and y offset before clicking or moving.",
            json!({"type":"object","properties":{
                "monitor_id":{"type":"integer"},
                "max_width":{"type":"integer","minimum":64,"maximum":3840,"default":1280},
                "max_height":{"type":"integer","minimum":64,"maximum":3840,"default":720},
                "format":{"type":"string","enum":["jpeg","png"],"default":"jpeg"}
            }}),
        ),
        tool(
            "devinorium_computer_windows",
            "List visible desktop windows with titles, applications, geometry, focus, and monitor ids on the machine running this thread.",
            json!({"type":"object","properties":{}}),
        ),
        tool(
            "devinorium_computer_move",
            "Move the pointer to absolute desktop input coordinates on the machine running this thread.",
            json!({"type":"object","properties":{
                "x":{"type":"integer"},
                "y":{"type":"integer"}
            },"required":["x","y"]}),
        ),
        tool(
            "devinorium_computer_click",
            "Move the pointer and click a mouse button at absolute desktop input coordinates. Scale positions from a fresh screenshot using its coordinate_width and coordinate_height, then add the monitor x and y offset.",
            json!({"type":"object","properties":{
                "x":{"type":"integer"},
                "y":{"type":"integer"},
                "button":{"type":"string","enum":["left","middle","right"],"default":"left"},
                "clicks":{"type":"integer","minimum":1,"maximum":3,"default":1}
            },"required":["x","y"]}),
        ),
        tool(
            "devinorium_computer_drag",
            "Drag with a mouse button between absolute desktop input coordinates.",
            json!({"type":"object","properties":{
                "start_x":{"type":"integer"},
                "start_y":{"type":"integer"},
                "x":{"type":"integer"},
                "y":{"type":"integer"},
                "button":{"type":"string","enum":["left","middle","right"],"default":"left"}
            },"required":["start_x","start_y","x","y"]}),
        ),
        tool(
            "devinorium_computer_key",
            "Press one key or a key combination. Use entries such as ctrl, alt, shift, meta, enter, tab, escape, arrows, f1 through f20, or one alphanumeric character.",
            json!({"type":"object","properties":{
                "keys":{"type":"array","minItems":1,"maxItems":8,"items":{"type":"string"}}
            },"required":["keys"]}),
        ),
        tool(
            "devinorium_computer_type",
            "Type Unicode text into the focused desktop application. Click the target field first.",
            json!({"type":"object","properties":{
                "text":{"type":"string","minLength":1,"maxLength":16384}
            },"required":["text"]}),
        ),
        tool(
            "devinorium_computer_scroll",
            "Scroll vertically or horizontally, optionally after moving the pointer. Positive vertical deltas scroll down and positive horizontal deltas scroll right.",
            json!({"type":"object","properties":{
                "x":{"type":"integer"},
                "y":{"type":"integer"},
                "delta_x":{"type":"integer","minimum":-120,"maximum":120,"default":0},
                "delta_y":{"type":"integer","minimum":-120,"maximum":120,"default":0}
            }}),
        ),
        tool(
            "devinorium_computer_release",
            "Release this thread's exclusive desktop ownership before the run ends. The next computer action can claim ownership again.",
            json!({"type":"object","properties":{}}),
        ),
        tool(
            "devinorium_usage_summary",
            "Read token, cache, and cost usage totals for the same user, optionally scoped to a project or thread.",
            json!({"type":"object","properties":{
                "since_day":{"type":"string","pattern":"^\\d{4}-\\d{2}-\\d{2}$"},
                "tz_offset_minutes":{"type":"integer"},
                "project_id":{"type":"integer"},
                "thread_id":{"type":"string"}
            }}),
        ),
        tool(
            "devinorium_usage_thread",
            "Read cumulative token, cache, and cost usage for one thread.",
            json!({"type":"object","properties":{
                "thread_id":{"type":"string"}
            },"required":["thread_id"]}),
        ),
        tool(
            "devinorium_delegate_task",
            "Delegate a bounded objective to a child thread. Async mode returns a task handle immediately; wait mode performs one bounded wait. The child inherits the current provider, model, and permission ceiling unless provider_id or model is explicitly set.",
            json!({"type":"object","properties":{
                "objective":{"type":"string"},
                "role":{"type":"string","description":"Optional role or specialization for the child agent"},
                "checkout":{"type":"string","enum":["shared","isolated"],"description":"`shared` reuses the parent thread checkout when one exists; `isolated` lets Devinorium create a separate worktree when available."},
                "project_id":{"type":"integer"},
                "title":{"type":"string"},
                "provider_id":{"type":"string"},
                "model":{"type":"string"},
                "reasoning_effort":{"type":"string"},
                "permission_mode":{"type":"string","enum":["normal","accept-edits","smart","bypass"]},
                "interaction_mode":{"type":"string","enum":["ask","plan","code"]},
                "mode":{"type":"string","enum":["async","wait"],"default":"async"},
                "timeout_ms":{"type":"integer","minimum":1,"maximum":300000,"default":30000},
                "idempotency_key":{"type":"string"}
            },"required":["objective"]}),
        ),
        tool(
            "devinorium_task_list",
            "List delegated tasks, optionally filtered to the current parent thread or a status.",
            page_schema(json!({
                "parent_thread_id":{"type":"string"},
                "status":{"type":"string"}
            })),
        ),
        tool(
            "devinorium_task_status",
            "Read a delegated task's status, result availability, latest result excerpt, and thread deep link.",
            json!({"type":"object","properties":{
                "task_id":{"type":"string"}
            },"required":["task_id"]}),
        ),
        tool(
            "devinorium_task_cancel",
            "Cancel a delegated task's active run.",
            json!({"type":"object","properties":{
                "task_id":{"type":"string"}
            },"required":["task_id"]}),
        ),
    ]
}

fn page_schema(properties: Value) -> Value {
    let mut properties = properties;
    let object = properties.as_object_mut().unwrap();
    object.insert(
        "limit".into(),
        json!({"type":"integer","minimum":1,"maximum":100,"default":20}),
    );
    object.insert("cursor".into(), json!({"type":"string"}));
    json!({"type":"object","properties":properties})
}

fn tool(name: &str, description: &str, input_schema: Value) -> Value {
    json!({
        "name": name,
        "description": description,
        "inputSchema": input_schema,
    })
}

fn page_schema_required(properties: Value, required: Vec<&str>) -> Value {
    let mut schema = page_schema(properties);
    schema["required"] = json!(required);
    schema
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn browser_tools_are_tab_control_only() {
        let tools = tools();
        let names: Vec<&str> = tools
            .iter()
            .filter_map(|tool| tool["name"].as_str())
            .collect();
        assert!(names.contains(&"devinorium_browser_open_tab"));
        assert!(names.contains(&"devinorium_browser_close_tab"));
        let browser_names: Vec<&str> = names
            .iter()
            .copied()
            .filter(|name| name.starts_with("devinorium_browser_"))
            .collect();
        assert_eq!(browser_names.len(), 2);
        assert!(!browser_names.iter().any(|name| {
            [
                "snapshot",
                "screenshot",
                "evaluate",
                "click",
                "type",
                "scroll",
            ]
            .iter()
            .any(|part| name.contains(part))
        }));
    }

    #[test]
    fn computer_tools_have_desktop_schemas() {
        let tools = tools();
        for name in [
            "devinorium_computer_status",
            "devinorium_computer_screenshot",
            "devinorium_computer_windows",
            "devinorium_computer_move",
            "devinorium_computer_click",
            "devinorium_computer_drag",
            "devinorium_computer_key",
            "devinorium_computer_type",
            "devinorium_computer_scroll",
            "devinorium_computer_release",
        ] {
            let tool = tools.iter().find(|tool| tool["name"] == name).unwrap();
            assert_eq!(tool["inputSchema"]["type"], "object");
        }
        let screenshot = tools
            .iter()
            .find(|tool| tool["name"] == "devinorium_computer_screenshot")
            .unwrap();
        assert_eq!(
            screenshot["inputSchema"]["properties"]["format"]["enum"][0],
            "jpeg"
        );
    }

    #[test]
    fn every_tool_has_schema_and_devinorium_prefix() {
        let tools = tools();
        assert!(tools.len() >= 12);
        for tool in tools {
            assert!(tool["name"].as_str().unwrap().starts_with("devinorium_"));
            assert!(tool["description"].as_str().unwrap().len() > 20);
            assert_eq!(tool["inputSchema"]["type"], "object");
        }
    }
}
