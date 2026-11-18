return {
  'vintharas/fzf-codesearch.nvim',
  url = 'sso://user/vintharas/fzf-codesearch.nvim',
  dependencies = { "ibhagwan/fzf-lua" },
  opts = {
    find_file = {
      opts = {
        cmd = "cs --max_num_results=20 --corpus=piper -l -i --local --enable_local_proxy=true --default_match_content_only=false --retrieve_end_user_credentials=false -- f:<query>",
      },
    },
    find_query = {
      enable_proximity = false,
    },
  }
}
