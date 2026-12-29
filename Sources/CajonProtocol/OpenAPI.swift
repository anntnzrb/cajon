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
                            "description": "Such as workspace web. Without it, the shortcut is removed"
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
                  "workspaces": {"type": "array", "items": {"type": "string"}},
                  "displays": {"type": "array", "items": {"$ref": "#/components/schemas/Display"}},
                  "windows": {"type": "array", "items": {"$ref": "#/components/schemas/Window"}},
                  "previous": {"type": "string"},
                  "focused": {"type": "integer"}
                }
              },
              "Display": {
                "type": "object",
                "required": ["frame", "id"],
                "properties": {
                  "id": {"type": "string"},
                  "frame": {"$ref": "#/components/schemas/Frame"}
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
                  "actions": {"type": "array", "items": {"type": "string"}},
                  "previous": {"type": "string"},
                  "focused": {"type": "integer"},
                  "calls": {"type": "array", "items": {"$ref": "#/components/schemas/Call"}}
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
                "required": ["ok", "problems", "status", "version", "windows"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "version": {"type": "string"},
                  "status": {"type": "string"},
                  "problems": {"type": "array", "items": {"$ref": "#/components/schemas/Problem"}},
                  "windows": {"type": "integer"},
                  "last_crash": {"type": "string", "format": "date-time"}
                }
              },
              "Problem": {
                "type": "object",
                "required": ["code", "fix", "message"],
                "properties": {
                  "code": {"type": "string"},
                  "message": {"type": "string"},
                  "fix": {"type": "string"}
                }
              },
              "Settings": {
                "type": "object",
                "required": ["ok", "persistent", "rules", "shortcuts", "version"],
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
                    "description": "The command of each shortcut"
                  },
                  "persistent": {
                    "type": "boolean",
                    "description": "Whether a change stays after a restart"
                  }
                }
              },
              "Refusal": {
                "type": "object",
                "required": ["error", "message", "ok"],
                "properties": {
                  "ok": {"type": "boolean"},
                  "error": {"type": "string"},
                  "message": {"type": "string"}
                }
              }
            }
          }
        }

        """#
}
