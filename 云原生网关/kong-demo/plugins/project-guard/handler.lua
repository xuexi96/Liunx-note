local ProjectGuard = {
  VERSION = "1.0.0",
  PRIORITY = 950,
}

function ProjectGuard:access(conf)
  local project = kong.request.get_header("X-Project")
  if not project or project == "" then
    return kong.response.exit(400, { message = "X-Project is required" })
  end

  for _, allowed in ipairs(conf.allowed_projects) do
    if project == allowed then
      -- 覆盖客户端可能伪造的同名头，上游只读取这个字段。
      kong.service.request.set_header("X-Demo-Project", allowed)
      kong.ctx.plugin.project = allowed
      return
    end
  end

  return kong.response.exit(403, { message = "project is not allowed" })
end

function ProjectGuard:header_filter(conf)
  local project = kong.ctx.plugin.project
  if conf.echo_project and project then
    kong.response.set_header("X-Accepted-Project", project)
  end
end

return ProjectGuard
