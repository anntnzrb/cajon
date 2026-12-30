/// The description of the HTTP API.
package enum OpenAPI {
    /// Tests compare it with the operations and with the replies.
    package static let document = #"""
        {
          "openapi": "3.1.0",
          "info": {"title": "cajon", "version": "\#(version)"},
          "paths": {
            "/state": {
              "get": {
                "operationId": "state",
                "summary": "Show the workspaces and windows",
                "responses": {
                  "200": {
                    "description": "The state after the request",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/State"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/workspace": {
              "post": {
                "operationId": "workspace",
                "summary": "Switch to a workspace",
                "requestBody": {
                  "required": true,
                  "content": {
                    "application/json": {
                      "schema": {
                        "type": "object",
                        "required": ["workspace"],
                        "properties": {
                          "workspace": {
                            "type": "string",
                            "pattern": "^[a-z0-9][a-z0-9-]{0,31}$",
                            "description": "1 to 32 lowercase letters, digits, or hyphens, without a hyphen at the start. previous returns to the workspace that was active before"
                          }
                        },
                        "additionalProperties": false
                      }
                    }
                  }
                },
                "responses": {
                  "200": {
                    "description": "The state after the request",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/State"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/send": {
              "post": {
                "operationId": "send",
                "summary": "Send a window, or the focused one, to a workspace",
                "requestBody": {
                  "required": true,
                  "content": {
                    "application/json": {
                      "schema": {
                        "type": "object",
                        "required": ["workspace"],
                        "properties": {
                          "workspace": {
                            "type": "string",
                            "pattern": "^[a-z0-9][a-z0-9-]{0,31}$",
                            "description": "1 to 32 lowercase letters, digits, or hyphens, without a hyphen at the start"
                          },
                          "window": {
                            "type": "integer",
                            "minimum": 0,
                            "description": "The number of the window, from state"
                          }
                        },
                        "additionalProperties": false
                      }
                    }
                  }
                },
                "responses": {
                  "200": {
                    "description": "The state after the request",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/State"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/focus": {
              "post": {
                "operationId": "focus",
                "summary": "Focus a window, and switch to its workspace if needed",
                "requestBody": {
                  "required": true,
                  "content": {
                    "application/json": {
                      "schema": {
                        "type": "object",
                        "required": ["window"],
                        "properties": {
                          "window": {
                            "type": "integer",
                            "minimum": 0,
                            "description": "The number of the window, from state"
                          }
                        },
                        "additionalProperties": false
                      }
                    }
                  }
                },
                "responses": {
                  "200": {
                    "description": "The state after the request",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/State"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/events": {
              "get": {
                "operationId": "events",
                "summary": "Follow the changes until one side closes, or print the last ones",
                "parameters": [
                  {
                    "name": "last",
                    "in": "query",
                    "description": "Print only this many earlier events, then end",
                    "schema": {"type": "integer", "minimum": 0}
                  },
                  {
                    "name": "debug",
                    "in": "query",
                    "description": "Add each call to macOS",
                    "schema": {"type": "boolean", "default": false}
                  }
                ],
                "responses": {
                  "200": {
                    "description": "One JSON object per line. Each one is an Event. Without last, the first one is a State",
                    "content": {
                      "application/x-ndjson": {
                        "schema": {
                          "oneOf": [
                            {"$ref": "#/components/schemas/State"},
                            {"$ref": "#/components/schemas/Event"}
                          ]
                        }
                      }
                    }
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/doctor": {
              "get": {
                "operationId": "doctor",
                "summary": "Say what is wrong and how to fix it",
                "responses": {
                  "200": {
                    "description": "ok is false when there is a problem",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Diagnosis"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/diagnostics": {
              "get": {
                "operationId": "diagnostics",
                "summary": "Print everything that helps to find a bug",
                "responses": {
                  "200": {
                    "description": "The report as Markdown, to paste into a bug report",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Diagnostics"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/settings": {
              "get": {
                "operationId": "settings",
                "summary": "Show the rules and the shortcuts",
                "responses": {
                  "200": {
                    "description": "The settings",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Settings"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/reload": {
              "post": {
                "operationId": "reload",
                "summary": "Read the settings file again, and start init again",
                "responses": {
                  "200": {
                    "description": "The settings",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Settings"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/rule": {
              "post": {
                "operationId": "rule",
                "summary": "Choose the workspace for the new windows of an app",
                "requestBody": {
                  "required": true,
                  "content": {
                    "application/json": {
                      "schema": {
                        "type": "object",
                        "required": ["app_id"],
                        "properties": {
                          "app_id": {"type": "string", "description": "The bundle ID, from state"},
                          "workspace": {
                            "type": "string",
                            "pattern": "^[a-z0-9][a-z0-9-]{0,31}$",
                            "description": "Without it, the rule is removed"
                          }
                        },
                        "additionalProperties": false
                      }
                    }
                  }
                },
                "responses": {
                  "200": {
                    "description": "The settings after the change",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Settings"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/bind": {
              "post": {
                "operationId": "bind",
                "summary": "Choose what a shortcut does",
                "requestBody": {
                  "required": true,
                  "content": {
                    "application/json": {
                      "schema": {
                        "type": "object",
                        "required": ["shortcut"],
                        "properties": {
                          "shortcut": {
                            "type": "string",
                            "description": "A key after its modifiers, such as option+shift+b"
                          },
                          "command": {
                            "type": "string",
                            "description": "Such as workspace web. Without it, the shortcut is removed. Only the settings file can make a shortcut start a program with run"
                          }
                        },
                        "additionalProperties": false
                      }
                    }
                  }
                },
                "responses": {
                  "200": {
                    "description": "The settings after the change",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Settings"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            },
            "/openapi.json": {
              "get": {
                "operationId": "openapi",
                "summary": "Describe the operations",
                "responses": {
                  "200": {
                    "description": "This document",
                    "content": {"application/json": {"schema": {"type": "object"}}}
                  },
                  "default": {
                    "description": "Refused, and nothing changed",
                    "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Refusal"}}}
                  }
                }
              }
            }
          },
          "components": {
            "schemas": {
              "State": {
                "type": "object",
                "required": ["active", "displays", "ok", "version", "windows", "workspaces"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "version": {"type": "string"},
                  "active": {"type": "string"},
                  "workspaces": {"type": "array", "items": {"$ref": "#/components/schemas/Workspace"}},
                  "displays": {"type": "array", "items": {"$ref": "#/components/schemas/Display"}},
                  "windows": {"type": "array", "items": {"$ref": "#/components/schemas/Window"}},
                  "previous": {"type": "string"},
                  "focused": {"type": "integer"}
                }
              },
              "Display": {
                "type": "object",
                "required": ["frame", "id", "main", "name", "usable", "workspace"],
                "properties": {
                  "id": {"type": "string", "description": "The same each time the display is connected"},
                  "name": {"type": "string"},
                  "main": {"type": "boolean"},
                  "workspace": {"type": "string", "description": "The workspace that it shows"},
                  "frame": {"$ref": "#/components/schemas/Frame"},
                  "usable": {"$ref": "#/components/schemas/Frame"}
                }
              },
              "Workspace": {
                "type": "object",
                "required": ["active", "name", "visible", "windows"],
                "properties": {
                  "name": {"type": "string"},
                  "display": {"type": "string", "description": "The id of the display that shows it, or that would show it"},
                  "visible": {"type": "boolean", "description": "Whether a display shows it now"},
                  "active": {"type": "boolean", "description": "Whether it has the keyboard"},
                  "windows": {"type": "array", "items": {"type": "integer"}}
                }
              },
              "Window": {
                "type": "object",
                "required": [
                  "app",
                  "app_id",
                  "focused",
                  "id",
                  "parked",
                  "pid",
                  "set_aside",
                  "title",
                  "workspace"
                ],
                "properties": {
                  "id": {"type": "integer"},
                  "app": {"type": "string"},
                  "app_id": {"type": "string"},
                  "title": {"type": "string"},
                  "pid": {"type": "integer"},
                  "workspace": {"type": "string"},
                  "display": {"type": "string", "description": "The id of the display of its workspace"},
                  "focused": {"type": "boolean"},
                  "parked": {"type": "boolean"},
                  "set_aside": {"type": "boolean"},
                  "frame": {"$ref": "#/components/schemas/Frame"}
                }
              },
              "Frame": {
                "type": "object",
                "required": ["height", "width", "x", "y"],
                "properties": {
                  "x": {"type": "number"},
                  "y": {"type": "number"},
                  "width": {"type": "number"},
                  "height": {"type": "number"}
                }
              },
              "Event": {
                "type": "object",
                "required": ["actions", "active", "cause", "ms", "result", "seq", "time", "trigger"],
                "properties": {
                  "seq": {"type": "integer"},
                  "time": {"type": "string", "format": "date-time"},
                  "cause": {"type": "string"},
                  "trigger": {"type": "string"},
                  "result": {"type": "string"},
                  "ms": {"type": "number"},
                  "active": {"type": "string"},
                  "displays": {"type": "array", "items": {"$ref": "#/components/schemas/Shown"}},
                  "actions": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": "What happened to the windows, such as park 7, restore 7, move 7, assign 7 10, open 7, or close 7"
                  },
                  "previous": {"type": "string"},
                  "focused": {"type": "integer"},
                  "calls": {"type": "array", "items": {"$ref": "#/components/schemas/Call"}}
                }
              },
              "Shown": {
                "type": "object",
                "required": ["id", "workspace"],
                "properties": {
                  "id": {"type": "string"},
                  "workspace": {"type": "string"}
                }
              },
              "Call": {
                "type": "object",
                "required": ["call", "ms", "pid", "result"],
                "properties": {
                  "call": {"type": "string"},
                  "pid": {"type": "integer"},
                  "result": {"type": "string"},
                  "ms": {"type": "number"},
                  "window": {"type": "integer"}
                }
              },
              "Diagnosis": {
                "type": "object",
                "required": ["displays", "ok", "problems", "status", "version", "windows"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "version": {"type": "string"},
                  "commit": {"type": "string", "description": "The commit that the running manager was built from. Missing when the build does not know it"},
                  "status": {"type": "string"},
                  "problems": {"type": "array", "items": {"$ref": "#/components/schemas/Problem"}},
                  "windows": {"type": "integer"},
                  "displays": {"type": "integer"},
                  "last_crash": {"type": "string", "format": "date-time"},
                  "settings_file": {"type": "string", "description": "The path of the settings file. Missing when no manager is running"}
                }
              },
              "Problem": {
                "type": "object",
                "required": ["code", "fix", "message"],
                "properties": {
                  "code": {
                    "type": "string",
                    "enum": ["not_running", "no_permission", "other_manager", "repeated_crashes", "secure_input", "shortcuts_refused", "stage_manager", "not_saved", "invalid_settings", "program_failed", "apps_not_allowed", "apps_not_answering", "windows_misplaced"]
                  },
                  "message": {"type": "string"},
                  "fix": {"type": "string"}
                }
              },
              "Diagnostics": {
                "type": "object",
                "required": ["ok", "text", "version"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "version": {"type": "string"},
                  "text": {"type": "string", "description": "Markdown, to paste into a bug report"}
                }
              },
              "Settings": {
                "type": "object",
                "required": ["check_updates", "file", "ok", "persistent", "rules", "shortcuts", "version"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "version": {"type": "string"},
                  "rules": {
                    "type": "object",
                    "additionalProperties": {"type": "string"},
                    "description": "The workspace of each bundle ID"
                  },
                  "shortcuts": {
                    "type": "object",
                    "additionalProperties": {"type": "string"},
                    "description": "The command or program of each shortcut"
                  },
                  "persistent": {
                    "type": "boolean",
                    "description": "Whether a change stays after a restart or reload"
                  },
                  "unsaved": {
                    "type": "string",
                    "enum": ["declared", "comments", "edited", "read_only", "init"],
                    "description": "Why a change does not stay after a restart or reload. Missing when persistent is true"
                  },
                  "check_updates": {
                    "type": "boolean",
                    "description": "Whether cajon asks GitHub once a day for a newer version"
                  },
                  "file": {
                    "type": "string",
                    "description": "The path of the settings file, also when it does not exist yet"
                  }
                }
              },
              "Refusal": {
                "type": "object",
                "required": ["error", "message", "ok"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "error": {
                    "type": "string",
                    "enum": ["bad_command", "bad_request", "unknown_operation", "invalid_workspace", "invalid_app", "invalid_shortcut", "program_not_allowed", "shortcut_refused", "invalid_settings", "not_saved", "window_not_found", "no_focused_window", "no_previous_workspace", "standby", "not_running", "no_reply"]
                  },
                  "message": {"type": "string"}
                }
              }
            }
          }
        }

        """#
}
