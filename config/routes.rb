Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: "users/registrations" }
  root to: "pages#home"
  resource :locale, only: :update

  namespace :host do
    resource :profile, only: %i[edit update]
    resource :calendar, only: :show
    get :find_cleaners, to: "bookings#find_cleaners"
    get :postal_code, to: "postal_codes#show"
    resources :properties, only: %i[index new create edit update destroy] do
      post :location_preview, on: :collection
      post :location_preview, on: :member
      resource :recommendation, only: :show
      resources :cleaner_profiles, only: :show
      resources :bookings, only: %i[new create] do
        get :availability, on: :collection
        post :bulk, on: :collection
      end
    end
    resources :bookings, only: %i[index show] do
      member do
        patch :cancel
        patch "start_requests/:request_id/approve", to: "cleaning_start_requests#approve", as: :approve_start
        patch "start_requests/:request_id/decline", to: "cleaning_start_requests#decline", as: :decline_start
        post :review
      end
    end
    resources :job_posts, only: %i[index new create show] do
      member do
        get :checkout
        patch :pay
        patch :cancel
        patch "applications/:application_id/hire", action: :hire, as: :hire_application
      end
    end
  end

  namespace :cleaner do
    get :requests, to: "bookings#requests"
    resource :profile, only: %i[show edit update]
    resource :availability, only: %i[edit update]
    resource :plan, only: %i[edit update]
    resource :schedule, only: :show
    resource :job_history, only: :show
    resources :jobs, only: %i[index show] do
      member do
        post :apply
        patch :withdraw
      end
    end
    resources :bookings, only: %i[index show] do
      member do
        get :confirmation, to: "confirmations#show"
        patch :accept
        patch :decline
        patch :start
        patch :cancel
        patch :complete
        patch "tasks/:task_id", action: :complete_task, as: :complete_task
      end
    end
  end

  # A conversa de um booking: host e cleaner usam o mesmo endereço, e o controller confere quem é.
  resources :bookings, only: [] do
    resources :messages, only: :create, controller: "booking_messages"
  end

  # Ajuda: tickets de quem está logado e as perguntas frequentes do seu perfil.
  resources :support_tickets, only: %i[index new create show] do
    member do
      post :reply
      patch :close
    end
  end
  resource :faq, only: :show
  resource :assistant, only: %i[show create]
  # Chat público da landing, sem login.
  resource :visitor_chat, only: %i[show create], path: "ask" do
    get :map, defaults: { format: :json }, constraints: { format: :json }
  end
  # Home-2: landing paralela, sem login, com o chat e o mapa públicos em JSON.
  resource :home_two, only: :show, path: "home-2", controller: "home_two" do
    post :chat
    get :map, defaults: { format: :json }, constraints: { format: :json }
  end
  resource :search, only: :show

  resources :notifications, only: :index do
    member do
      patch :read
    end
    collection do
      patch :read_all
    end
  end

  resource :impersonation, only: :destroy

  namespace :admin do
    root to: "dashboard#show"
    resources :hosts, only: %i[index]
    resources :properties, only: %i[index]
    resources :cleaners, only: %i[index update]
    resources :bookings, only: %i[index show]
    resource :observability, only: :show, controller: "observability"
    resource :qa, only: :show, controller: "qa"
    resource :impersonation, only: :create
    resources :support_tickets, only: %i[index show] do
      member do
        post :reply
        patch :close
      end
    end
  end

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
