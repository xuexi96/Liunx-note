local typedefs = require "kong.db.schema.typedefs"

return {
  name = "project-guard",
  fields = {
    { consumer = typedefs.no_consumer },
    { protocols = typedefs.protocols_http },
    { config = {
        type = "record",
        fields = {
          { allowed_projects = {
              type = "array",
              required = true,
              len_min = 1,
              elements = {
                type = "string",
                len_min = 1,
                len_max = 32,
                match = "^[a-z0-9_-]+$",
              },
          } },
          { echo_project = { type = "boolean", default = false } },
        },
    } },
  },
}
