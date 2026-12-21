class WelcomeController < ApplicationController
  def show
    @version = Rails.root.join('VERSION').read.chomp
  end
end
